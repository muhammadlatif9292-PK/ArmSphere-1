import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { InvitationPanel } from '@/components/InvitationPanel';

function mockJsonResponse(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('InvitationPanel — Phase C2 Waitlist API Integration', () => {
  beforeEach(() => {
    vi.restoreAllMocks();
  });

  afterEach(() => {
    cleanup();
  });

  it('rejects invalid email locally without calling POST /api/v1/waitlist', () => {
    const fetchSpy = vi.spyOn(globalThis, 'fetch');
    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);

    fireEvent.change(screen.getByLabelText(/email address/i), {
      target: { value: 'not-an-email' },
    });
    fireEvent.click(screen.getByRole('button', { name: /join the founding list/i }));

    expect(fetchSpy).not.toHaveBeenCalled();
    expect(screen.getByRole('alert').textContent).toMatch(/valid email address/i);
  });

  it('shows anti-enumeration pending verification copy on HTTP 202', async () => {
    const fetchSpy = vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      mockJsonResponse(202, {
        success: true,
        data: {
          status: 'verification_pending',
          message:
            'If this email is eligible, a verification link has been sent. Please check your inbox.',
        },
      })
    );

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    fireEvent.change(screen.getByLabelText(/email address/i), {
      target: { value: 'puller@example.com' },
    });
    fireEvent.click(screen.getByRole('button', { name: /join the founding list/i }));

    await waitFor(() => {
      expect(screen.getByText(/^check your inbox$/i)).toBeTruthy();
    });

    expect(fetchSpy).toHaveBeenCalledWith(
      '/api/v1/waitlist',
      expect.objectContaining({
        method: 'POST',
        credentials: 'same-origin',
        body: JSON.stringify({
          email: 'puller@example.com',
          consentMarketing: false,
          publicDisplayOptIn: false,
        }),
      })
    );
    expect(screen.getByRole('status').textContent).toMatch(
      /if this email is eligible/i
    );
  });

  it('fails closed on 503 WAITLIST_DISABLED and never shows success', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      mockJsonResponse(503, {
        success: false,
        code: 'WAITLIST_DISABLED',
        detail: 'An internal server error occurred.',
      })
    );

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    fireEvent.change(screen.getByLabelText(/email address/i), {
      target: { value: 'puller@example.com' },
    });
    fireEvent.click(screen.getByRole('button', { name: /join the founding list/i }));

    await waitFor(() => {
      expect(screen.getByRole('alert').textContent).toMatch(/currently closed/i);
    });
    expect(screen.queryByText(/check your inbox/i)).toBeNull();
  });

  it('fails closed on 503 EMAIL_PROVIDER_UNCONFIGURED / EMAIL_DELIVERY_FAILED', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      mockJsonResponse(503, {
        success: false,
        code: 'EMAIL_PROVIDER_UNCONFIGURED',
        detail: 'An internal server error occurred.',
      })
    );

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    fireEvent.change(screen.getByLabelText(/email address/i), {
      target: { value: 'puller@example.com' },
    });
    fireEvent.click(screen.getByRole('button', { name: /join the founding list/i }));

    await waitFor(() => {
      expect(screen.getByRole('alert').textContent).toMatch(
        /delivery is temporarily unavailable/i
      );
    });
    expect(screen.queryByText(/check your inbox/i)).toBeNull();
  });

  it('handles HTTP 429 rate limiting and network errors gracefully without fake success', async () => {
    const fetchSpy = vi
      .spyOn(globalThis, 'fetch')
      .mockResolvedValueOnce(mockJsonResponse(429, { success: false }))
      .mockRejectedValueOnce(new TypeError('Failed to fetch'));

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    const input = screen.getByLabelText(/email address/i);
    const submit = screen.getByRole('button', { name: /join the founding list/i });

    fireEvent.change(input, { target: { value: 'puller@example.com' } });
    fireEvent.click(submit);

    await waitFor(() => {
      expect(screen.getByRole('alert').textContent).toMatch(/too many requests/i);
    });

    fireEvent.click(submit);
    await waitFor(() => {
      expect(screen.getByRole('alert').textContent).toMatch(
        /unable to reach armsphere/i
      );
    });

    expect(fetchSpy).toHaveBeenCalledTimes(2);
    expect(screen.queryByText(/check your inbox/i)).toBeNull();
  });
});
