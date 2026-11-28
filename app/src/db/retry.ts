import { logger } from '../middleware/logger';

interface RetryOptions {
  maxAttempts?: number;
  baseDelayMs?: number;
  maxDelayMs?: number;
  label?: string;
}

/**
 * Retries an async operation with exponential backoff + full jitter.
 * This is the standard pattern for handling transient DB connection errors
 * and is cited in AWS architecture best practices.
 *
 * Full-jitter formula: delay = random(0, min(maxDelay, base * 2^attempt))
 */
export async function withRetry<T>(
  operation: () => Promise<T>,
  options: RetryOptions = {},
): Promise<T> {
  const { maxAttempts = 3, baseDelayMs = 100, maxDelayMs = 5000, label = 'operation' } = options;

  let lastError: Error = new Error('Unknown error');

  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      return await operation();
    } catch (err) {
      lastError = err instanceof Error ? err : new Error(String(err));

      if (attempt === maxAttempts) break;

      const capDelay = Math.min(maxDelayMs, baseDelayMs * Math.pow(2, attempt - 1));
      const jitteredDelay = Math.random() * capDelay;

      logger.warn(
        {
          label,
          attempt,
          maxAttempts,
          next_retry_ms: Math.round(jitteredDelay),
          err: lastError.message,
        },
        `${label} failed — retrying with backoff`,
      );

      await new Promise((resolve) => setTimeout(resolve, jitteredDelay));
    }
  }

  logger.error({ label, maxAttempts, err: lastError.message }, `${label} failed after all retries`);
  throw lastError;
}
