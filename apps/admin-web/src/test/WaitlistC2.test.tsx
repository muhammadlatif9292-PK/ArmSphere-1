import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { InvitationPanel } from '@/components/InvitationPanel';

function mockJsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('InvitationPanel — Simplified Pre-Launch Interest List & Counter', () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it('rejects invalid email locally without calling POST /api/v1/launch-interest', async () => {
    const fetchSpy = vi
      .fn()
      .mockResolvedValue(mockJsonResponse({ success: true, data: { count: 20, approximate: true, threshold: 5 } }, 200));
    vi.stubGlobal('fetch', fetchSpy);

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    await waitFor(() => expect(fetchSpy).toHaveBeenCalledTimes(1));
    expect(screen.queryByTestId('interest-counter')).toBeNull();

    fireEvent.change(screen.getByLabelText(/your email address/i), {
      target: { value: 'not-an-email' },
    });
    fireEvent.click(screen.getByRole('button', { name: /notify me when armsphere launches/i }));

    expect(screen.getByText(/please enter a valid email address\./i)).toBeTruthy();
    expect(fetchSpy).toHaveBeenCalledTimes(1); // count GET only
  });

  it('hides counter below 25 real signups and reveals rounded 25+ count once milestone is crossed', async () => {
    const fetchSpy = vi
      .fn()
      .mockResolvedValueOnce(
        mockJsonResponse({ success: true, data: { count: 5, approximate: true, threshold: 5 } }, 200)
      )
      .mockResolvedValueOnce(
        mockJsonResponse(
          {
            success: true,
            data: {
              status: 'recorded',
              message: "You're on the ArmSphere interest list. We'll let you know when the app is ready.",
            },
          },
          202
        )
      )
      .mockResolvedValueOnce(
        mockJsonResponse({ success: true, data: { count: 25, approximate: true, threshold: 5 } }, 200)
      );
    vi.stubGlobal('fetch', fetchSpy);

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    await waitFor(() => expect(fetchSpy).toHaveBeenCalledTimes(1));
    expect(screen.queryByTestId('interest-counter')).toBeNull();
    expect(screen.queryByText('< 5')).toBeNull();
    expect(screen.queryByText('5+')).toBeNull();

    fireEvent.change(screen.getByLabelText(/your email address/i), {
      target: { value: '  Athlete@Example.COM  ' },
    });
    fireEvent.click(screen.getByRole('button', { name: /notify me when armsphere launches/i }));

    await waitFor(() => {
      expect(screen.getByText(/you're on the armsphere interest list\./i)).toBeTruthy();
      expect(screen.getByText(/we'll let you know when the app is ready\./i)).toBeTruthy();
      expect(screen.getByText('25+')).toBeTruthy();
      expect(screen.getByText(/^expressions of interest$/i)).toBeTruthy();
    });

    expect(fetchSpy).toHaveBeenNthCalledWith(
      2,
      '/api/v1/launch-interest',
      expect.objectContaining({
        method: 'POST',
        credentials: 'same-origin',
        body: JSON.stringify({ email: 'Athlete@Example.COM' }),
      })
    );
  });

  it('hides counter gracefully when count endpoint fails without breaking the form', async () => {
    const fetchSpy = vi.fn().mockRejectedValue(new TypeError('Failed to fetch'));
    vi.stubGlobal('fetch', fetchSpy);

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    await waitFor(() => expect(fetchSpy).toHaveBeenCalledTimes(1));

    expect(screen.queryByTestId('interest-counter')).toBeNull();
    expect(
      (screen.getByRole('button', { name: /notify me when armsphere launches/i }) as HTMLButtonElement).disabled
    ).toBe(false);
  });

  it('surfaces rate limit cleanly without showing success', async () => {
    const fetchSpy = vi
      .fn()
      .mockResolvedValueOnce(mockJsonResponse({ success: true, data: { count: 3 } }, 200))
      .mockResolvedValueOnce(mockJsonResponse({ success: false }, 429));
    vi.stubGlobal('fetch', fetchSpy);

    render(<InvitationPanel mode="open" onOpenPrivacy={vi.fn()} />);
    fireEvent.change(screen.getByLabelText(/your email address/i), {
      target: { value: 'fast@example.com' },
    });
    fireEvent.click(screen.getByRole('button', { name: /notify me when armsphere launches/i }));

    await waitFor(() => {
      expect(screen.getByText(/too many requests\./i)).toBeTruthy();
    });
    expect(screen.queryByText(/you're on the armsphere interest list\./i)).toBeNull();
  });

  it('keeps form disabled and skips count fetch when mode is coming_soon', () => {
    const fetchSpy = vi
      .fn()
      .mockResolvedValue(mockJsonResponse({ success: true, data: { count: 0, approximate: true, threshold: 5 } }, 200));
    vi.stubGlobal('fetch', fetchSpy);

    render(<InvitationPanel mode="coming_soon" onOpenPrivacy={vi.fn()} />);
    const input = screen.getByLabelText(/your email address/i) as HTMLInputElement;
    const submit = screen.getByRole('button', { name: /notify me when armsphere launches/i }) as HTMLButtonElement;
    expect(input.disabled).toBe(true);
    expect(submit.disabled).toBe(true);
    expect(screen.getByText(/paused temporarily/i)).toBeTruthy();
    expect(screen.queryByTestId('interest-counter')).toBeNull();
    expect(fetchSpy).not.toHaveBeenCalled();
  });
});
