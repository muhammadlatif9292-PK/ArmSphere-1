import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('@/config/release.json', () => ({
  default: {
    available: false,
    channel: 'production',
  },
}));

import App from '@/App';

function mockReducedMotion(matches: boolean) {
  Object.defineProperty(window, 'matchMedia', {
    writable: true,
    value: vi.fn().mockImplementation((query: string) => ({
      matches: query.includes('prefers-reduced-motion') ? matches : false,
      media: query,
      onchange: null,
      addListener: vi.fn(),
      removeListener: vi.fn(),
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      dispatchEvent: vi.fn(),
    })),
  });
}

describe('ArmSphere Launch Hub — Simplified Pre-Launch Experience', () => {
  beforeEach(() => {
    window.history.replaceState({}, '', '/');
    mockReducedMotion(false);
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(
        new Response(
          JSON.stringify({ success: true, data: { count: 0, approximate: true, threshold: 5 } }),
          {
            status: 200,
            headers: { 'Content-Type': 'application/json' },
          }
        )
      )
    );
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it('renders the 6-beat cinematic opening, simplified one-field interest form, and zero Founder 50 copy', async () => {
    render(<App />);

    expect(screen.getByTestId('cinematic-film-track')).toBeTruthy();
    expect(screen.getByRole('heading', { name: /the table is set\./i })).toBeTruthy();

    // All 6 chapters present in the semantic screen-reader outline
    expect(screen.getByText(/EVERY MATCH STARTS WITH CONTROL\./i)).toBeTruthy();
    expect(screen.getByText(/READY… GO\./i)).toBeTruthy();
    expect(screen.getByText(/STRENGTH\. TECHNIQUE\. RESPECT\./i)).toBeTruthy();
    expect(screen.getByText(/EARNED AT THE PAD\./i)).toBeTruthy();
    expect(screen.getByText(/A SPORT\. A COMMUNITY\. A NEW HOME\./i)).toBeTruthy();

    // Muted by default + honest audio note when clicked before final film exists
    const soundBtn = screen.getByRole('button', { name: /sound muted/i });
    expect(soundBtn.getAttribute('aria-pressed')).toBe('false');
    fireEvent.click(soundBtn);
    expect(screen.getByText(/audio arrives with the final film/i)).toBeTruthy();

    // Simplified single-field interest form (no Founder 50, no cap, no password)
    expect(screen.getByRole('heading', { name: /armsphere is coming\./i })).toBeTruthy();
    const emailInput = screen.getByLabelText(/your email address/i) as HTMLInputElement;
    const submitBtn = screen.getByRole('button', {
      name: /notify me when armsphere launches/i,
    }) as HTMLButtonElement;
    expect(emailInput.disabled).toBe(false);
    expect(submitBtn.disabled).toBe(false);
    expect(screen.queryByText(/001 — 050/i)).toBeNull();
    expect(screen.queryByText(/founder 50/i)).toBeNull();
    expect(screen.queryByText(/founding list/i)).toBeNull();
    expect(screen.getByText(/early launch period/i)).toBeTruthy();

    // Privacy-safe approximate counter hides exact counts below 5
    await waitFor(() => {
      expect(screen.getByTestId('interest-counter')).toBeTruthy();
      expect(screen.getByText('< 5')).toBeTruthy();
      expect(screen.getByText(/expressions of interest so far/i)).toBeTruthy();
    });

    // Scope guardrails: no web login, no /preview route, honest concept imagery note
    expect(screen.queryByRole('link', { name: /preview/i })).toBeNull();
    expect(screen.queryByRole('button', { name: /sign in|log in/i })).toBeNull();
    expect(screen.getByText(/concept imagery shown/i)).toBeTruthy();
  });

  it('falls back to a stacked static storyboard when prefers-reduced-motion is enabled', () => {
    mockReducedMotion(true);
    render(<App />);

    expect(screen.queryByTestId('cinematic-film-track')).toBeNull();
    expect(screen.getByTestId('chapter-table')).toBeTruthy();
    expect(screen.getByTestId('chapter-grip')).toBeTruthy();
    expect(screen.getByTestId('chapter-call')).toBeTruthy();
    expect(screen.getByTestId('chapter-battle')).toBeTruthy();
    expect(screen.getByTestId('chapter-aftermath')).toBeTruthy();
    expect(screen.getByTestId('chapter-reveal')).toBeTruthy();
  });

  it('opens and closes the accessible Privacy Notice dialog, traps focus, and supports direct /privacy entry', () => {
    const backSpy = vi.spyOn(window.history, 'back').mockImplementation(() => {
      window.history.replaceState({}, '', '/');
      window.dispatchEvent(new PopStateEvent('popstate'));
    });

    render(<App />);

    fireEvent.click(screen.getByRole('button', { name: /^privacy$/i }));
    expect(
      screen.getByRole('dialog', { name: /interest list privacy notice/i })
    ).toBeTruthy();
    expect(window.location.pathname).toBe('/privacy');

    const topClose = screen.getByRole('button', { name: /close privacy notice/i });
    const bottomClose = screen.getByRole('button', { name: /^close$/i });
    expect(document.activeElement).toBe(topClose);
    fireEvent.keyDown(window, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(bottomClose);
    fireEvent.keyDown(window, { key: 'Tab' });
    expect(document.activeElement).toBe(topClose);

    fireEvent.keyDown(window, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(backSpy).toHaveBeenCalledTimes(1);
    expect(window.location.pathname).toBe('/');
    backSpy.mockRestore();

    cleanup();
    window.history.replaceState({}, '', '/privacy');
    render(<App />);
    expect(
      screen.getByRole('dialog', { name: /interest list privacy notice/i })
    ).toBeTruthy();
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(window.location.pathname).toBe('/');
  });

  it('respects reduced motion and moves focus when jumping to Interest List', () => {
    mockReducedMotion(true);
    const scrollSpy = vi.spyOn(Element.prototype, 'scrollIntoView');
    render(<App />);

    const headerButtons = screen.getAllByRole('button', { name: /interest list/i });
    fireEvent.click(headerButtons[0]);
    expect(scrollSpy).toHaveBeenCalledWith({ behavior: 'auto', block: 'start' });
    expect(document.activeElement?.id).toBe('invitation-heading');
    scrollSpy.mockRestore();
  });
});
