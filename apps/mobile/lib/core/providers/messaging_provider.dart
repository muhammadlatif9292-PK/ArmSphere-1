import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../cache/mythic_swr_cache.dart';
import 'state_providers.dart';
import '../../features/auth/providers/auth_provider.dart';

class ConversationsNotifier
    extends AutoDisposeAsyncNotifier<List<Map<String, dynamic>>> {
  Timer? _pollingTimer;
  bool _isPolling = false;
  bool _disposed = false;

  @override
  Future<List<Map<String, dynamic>>> build() async {
    _disposed = false;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    final repo = ref.watch(messagingRepositoryProvider);
    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);

    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _pollConversations();
    });

    ref.onDispose(() {
      _disposed = true;
      _pollingTimer?.cancel();
      _pollingTimer = null;
    });

    final cached = store.readRaw(scope, MythicSwrKeys.inboxConversations);
    if (cached != null && cached.payload is List) {
      final cachedList = (cached.payload as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      Future<void>.microtask(() => _revalidateInBackground(scope));
      return cachedList;
    }

    final fresh = await repo.getConversations();
    await store.writeRaw(scope, MythicSwrKeys.inboxConversations, fresh);
    return fresh;
  }

  Future<void> _revalidateInBackground(String scope) async {
    if (_disposed) return;
    ref.read(inboxSwrMetaProvider.notifier).state = ref
        .read(inboxSwrMetaProvider)
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final repo = ref.read(messagingRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      final fresh = await repo.getConversations();
      if (_disposed) return;
      await store.writeRaw(scope, MythicSwrKeys.inboxConversations, fresh);
      state = AsyncValue.data(fresh);
      ref.read(inboxSwrMetaProvider.notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      ref.read(inboxSwrMetaProvider.notifier).state = ref
          .read(inboxSwrMetaProvider)
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Explicit non-destructive refresh / retry keeping cached inbox threads visible.
  Future<void> refresh() async {
    final scope = resolveSwrUserScope(ref);
    if (!state.hasValue) {
      ref.invalidateSelf();
      return;
    }
    await _revalidateInBackground(scope);
  }

  Future<void> _pollConversations() async {
    if (_isPolling || _disposed) return;
    _isPolling = true;
    try {
      final repo = ref.read(messagingRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      final scope = resolveSwrUserScope(ref);
      final updatedList = await repo.getConversations();
      if (_disposed) return;
      await store.writeRaw(scope, MythicSwrKeys.inboxConversations, updatedList);
      if (state.hasValue && state.value != null) {
        if (_hasListChanged(state.value!, updatedList)) {
          state = AsyncValue.data(updatedList);
        }
      } else {
        state = AsyncValue.data(updatedList);
      }
    } catch (_) {
      // Silently ignore network errors during periodic background polling
    } finally {
      _isPolling = false;
    }
  }

  bool _hasListChanged(
      List<Map<String, dynamic>> oldList, List<Map<String, dynamic>> newList) {
    if (oldList.length != newList.length) return true;
    for (int i = 0; i < oldList.length; i++) {
      if (oldList[i]['id'] != newList[i]['id'] ||
          oldList[i]['unreadCount'] != newList[i]['unreadCount'] ||
          oldList[i]['lastMessage']?['id'] !=
              newList[i]['lastMessage']?['id'] ||
          oldList[i]['lastMessage']?['content'] !=
              newList[i]['lastMessage']?['content']) {
        return true;
      }
    }
    return false;
  }

  Future<Map<String, dynamic>?> getOrCreateConversation(
      String participantId) async {
    try {
      final repo = ref.read(messagingRepositoryProvider);
      final res = await repo.getOrCreateConversation(participantId);
      final store = ref.read(mythicSwrStoreProvider);
      final scope = resolveSwrUserScope(ref);
      await store.invalidateKey(scope, MythicSwrKeys.inboxConversations);
      ref.invalidateSelf();
      return res;
    } catch (_) {
      return null;
    }
  }
}

final conversationsProvider = AsyncNotifierProvider.autoDispose<
    ConversationsNotifier, List<Map<String, dynamic>>>(() {
  return ConversationsNotifier();
});

class MessageThreadNotifier
    extends AutoDisposeFamilyAsyncNotifier<List<Map<String, dynamic>>, String> {
  Timer? _pollingTimer;
  bool _isPolling = false;
  bool _disposed = false;

  @override
  Future<List<Map<String, dynamic>>> build(String arg) async {
    _disposed = false;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    final repo = ref.watch(messagingRepositoryProvider);
    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cacheKey = MythicSwrKeys.inboxThread(arg);

    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _pollMessages();
    });

    ref.onDispose(() {
      _disposed = true;
      _pollingTimer?.cancel();
      _pollingTimer = null;
    });

    // Cache-first immediate render on revisit (MYTH-06C): never block UI with a
    // skeleton or wait on markConversationAsRead when cached messages exist.
    final cached = store.readRaw(scope, cacheKey);
    if (cached != null && cached.payload is List) {
      final cachedList = (cached.payload as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      Future<void>.microtask(() => _revalidateInBackground(scope));
      return cachedList;
    }

    // First-ever empty load: mark read without blocking fetch failure, then cache.
    unawaited(_markReadQuietly(arg));
    final fresh = await repo.getConversationMessages(arg);
    await store.writeRaw(scope, cacheKey, fresh);
    return fresh;
  }

  Future<void> _markReadQuietly(String conversationId) async {
    try {
      await ref
          .read(messagingRepositoryProvider)
          .markConversationAsRead(conversationId);
    } catch (_) {}
  }

  Future<void> _revalidateInBackground(String scope) async {
    if (_disposed) return;
    final metaNotifier = ref.read(chatThreadSwrMetaProvider(arg).notifier);
    metaNotifier.state = ref
        .read(chatThreadSwrMetaProvider(arg))
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final repo = ref.read(messagingRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      unawaited(_markReadQuietly(arg));
      final fresh = await repo.getConversationMessages(arg);
      if (_disposed) return;
      await store.writeRaw(scope, MythicSwrKeys.inboxThread(arg), fresh);
      state = AsyncValue.data(fresh);
      metaNotifier.state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      // Non-destructive error: keep cached messages visible and surface retry banner.
      metaNotifier.state = ref
          .read(chatThreadSwrMetaProvider(arg))
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Explicit non-destructive refresh / retry keeping cached messages visible.
  Future<void> refresh() async {
    final scope = resolveSwrUserScope(ref);
    if (!state.hasValue) {
      ref.invalidateSelf();
      return;
    }
    await _revalidateInBackground(scope);
  }

  Future<void> _pollMessages() async {
    if (_isPolling || _disposed) return;
    _isPolling = true;
    try {
      final repo = ref.read(messagingRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      final scope = resolveSwrUserScope(ref);
      final newMessages = await repo.getConversationMessages(arg);
      if (_disposed) return;
      await store.writeRaw(scope, MythicSwrKeys.inboxThread(arg), newMessages);
      if (state.hasValue && state.value != null) {
        if (_hasMessagesChanged(state.value!, newMessages)) {
          state = AsyncValue.data(newMessages);
          unawaited(_markReadQuietly(arg));
        }
      } else {
        state = AsyncValue.data(newMessages);
      }
    } catch (_) {
      // Silently ignore network errors during periodic background polling
    } finally {
      _isPolling = false;
    }
  }

  bool _hasMessagesChanged(
      List<Map<String, dynamic>> oldList, List<Map<String, dynamic>> newList) {
    if (oldList.length != newList.length) return true;
    for (int i = 0; i < oldList.length; i++) {
      if (oldList[i]['id'] != newList[i]['id'] ||
          oldList[i]['content'] != newList[i]['content'] ||
          oldList[i]['isEdited'] != newList[i]['isEdited'] ||
          oldList[i]['isDeleted'] != newList[i]['isDeleted']) {
        return true;
      }
    }
    return false;
  }

  Future<void> _syncThreadAndInboxCache(
      List<Map<String, dynamic>> updatedMessages) async {
    final store = ref.read(mythicSwrStoreProvider);
    final scope = resolveSwrUserScope(ref);
    await store.writeRaw(scope, MythicSwrKeys.inboxThread(arg), updatedMessages);
    await store.invalidateKey(scope, MythicSwrKeys.inboxConversations);
    ref.read(chatThreadSwrMetaProvider(arg).notifier).state = SwrSurfaceMeta(
      isRefreshing: false,
      lastUpdatedAt: DateTime.now(),
    );
  }

  Future<bool> sendMessage(String content) async {
    try {
      final repo = ref.read(messagingRepositoryProvider);
      await repo.sendMessage(arg, content);
      final newMessages = await repo.getConversationMessages(arg);
      await _syncThreadAndInboxCache(newMessages);
      state = AsyncValue.data(newMessages);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> editMessage(String messageId, String content) async {
    try {
      final repo = ref.read(messagingRepositoryProvider);
      await repo.editMessage(messageId, content);
      final newMessages = await repo.getConversationMessages(arg);
      await _syncThreadAndInboxCache(newMessages);
      state = AsyncValue.data(newMessages);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteMessage(String messageId) async {
    try {
      final repo = ref.read(messagingRepositoryProvider);
      await repo.deleteMessage(messageId);
      final newMessages = await repo.getConversationMessages(arg);
      await _syncThreadAndInboxCache(newMessages);
      state = AsyncValue.data(newMessages);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final messageThreadProvider = AsyncNotifierProvider.autoDispose
    .family<MessageThreadNotifier, List<Map<String, dynamic>>, String>(() {
  return MessageThreadNotifier();
});
