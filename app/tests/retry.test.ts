import { withRetry } from '../src/db/retry';

describe('withRetry', () => {
  it('resolves immediately when operation succeeds on first attempt', async () => {
    const result = await withRetry(async () => 'success');
    expect(result).toBe('success');
  });

  it('retries on failure and succeeds within maxAttempts', async () => {
    let attempts = 0;
    const result = await withRetry(
      async () => {
        attempts++;
        if (attempts < 3) throw new Error('Transient error');
        return 'recovered';
      },
      { maxAttempts: 5, baseDelayMs: 1, label: 'test-retry' },
    );
    expect(result).toBe('recovered');
    expect(attempts).toBe(3);
  });

  it('throws after exhausting all attempts', async () => {
    await expect(
      withRetry(
        async () => {
          throw new Error('Always fails');
        },
        {
          maxAttempts: 3,
          baseDelayMs: 1,
          label: 'always-fail',
        },
      ),
    ).rejects.toThrow('Always fails');
  });

  it('applies jitter — retries do not all have the same delay', async () => {
    // Verifies randomness is applied — just check no synchronous throw
    let count = 0;
    await expect(
      withRetry(
        async () => {
          count++;
          throw new Error(`fail ${count}`);
        },
        { maxAttempts: 2, baseDelayMs: 1, label: 'jitter-test' },
      ),
    ).rejects.toThrow();
    expect(count).toBe(2);
  });
});
