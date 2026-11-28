import { Request, Response, NextFunction } from 'express';
import { ZodError } from 'zod';
import { logger } from './logger';

export class AppError extends Error {
  constructor(
    public readonly statusCode: number,
    message: string,
    public readonly code?: string,
  ) {
    super(message);
    this.name = 'AppError';
  }
}

/**
 * Wraps an async Express route handler so rejected promises are forwarded to
 * the global error handler and Express receives `void` instead of `Promise<void>`.
 */
export function asyncHandler(
  fn: (req: Request, res: Response, next: NextFunction) => Promise<void>,
): (req: Request, res: Response, next: NextFunction) => void {
  return (req: Request, res: Response, next: NextFunction): void => {
    void fn(req, res, next).catch(next);
  };
}

/**
 * Global error handler — must be registered LAST via app.use().
 * Returns consistent JSON error envelopes and never leaks stack traces in prod.
 */
export function errorHandler(
  err: Error,
  req: Request,
  res: Response,
  _next: NextFunction,
): void {
  const requestId = req.headers['x-request-id'] as string;

  // Zod validation errors → 400 Bad Request
  if (err instanceof ZodError) {
    res.status(400).json({
      error: 'Validation failed',
      code: 'VALIDATION_ERROR',
      details: err.errors,
      request_id: requestId,
    });
    return;
  }

  // Known application errors
  if (err instanceof AppError) {
    res.status(err.statusCode).json({
      error: err.message,
      code: err.code ?? 'APP_ERROR',
      request_id: requestId,
    });
    return;
  }

  // Unknown / unexpected errors
  logger.error({ err, request_id: requestId }, 'Unhandled error');

  res.status(500).json({
    error: 'Internal server error',
    code: 'INTERNAL_ERROR',
    request_id: requestId,
    // Only expose message in development
    ...(process.env.NODE_ENV === 'development' ? { detail: err.message } : {}),
  });
}
