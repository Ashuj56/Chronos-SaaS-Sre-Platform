import { Router, Request, Response } from 'express';
import { z } from 'zod';
import { pool } from '../db/pool';
import { AppError, asyncHandler } from '../middleware/errorHandler';

export const timeEntriesRouter = Router();

interface TimeEntryRow {
  id: string;
  tenant_id: string;
  project_id: string;
  user_id: string;
  description: string | null;
  hours: string;
  logged_date: Date;
  created_at: Date;
}

// ─── Validation schemas ───────────────────────────────────────────────────────
const CreateTimeEntrySchema = z.object({
  tenant_id: z.string().uuid(),
  project_id: z.string().uuid(),
  user_id: z.string().min(1).max(200),
  description: z.string().max(1000).optional(),
  hours: z.number().positive().max(24),
  logged_date: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/)
    .optional(),
});

function getTenantId(req: Request): string {
  const tenantId = req.headers['x-tenant-id'] as string | undefined;
  if (!tenantId) throw new AppError(400, 'Missing required header: x-tenant-id', 'MISSING_TENANT');
  return tenantId;
}

// ─── GET /api/v1/time-entries ─────────────────────────────────────────────────
timeEntriesRouter.get(
  '/',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const tenantId = getTenantId(req);
    const projectId = req.query['project_id'] as string | undefined;

    let query =
      'SELECT id, tenant_id, project_id, user_id, description, hours, logged_date, created_at FROM time_entries WHERE tenant_id = $1';
    const params: string[] = [tenantId];

    if (projectId) {
      query += ' AND project_id = $2';
      params.push(projectId);
    }

    query += ' ORDER BY logged_date DESC, created_at DESC';
    const result = await pool.query<TimeEntryRow>(query, params);
    res.json({ data: result.rows, count: result.rowCount });
  }),
);

// ─── POST /api/v1/time-entries ────────────────────────────────────────────────
timeEntriesRouter.post(
  '/',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const body = CreateTimeEntrySchema.parse(req.body);
    const result = await pool.query<TimeEntryRow>(
      `INSERT INTO time_entries (tenant_id, project_id, user_id, description, hours, logged_date)
       VALUES ($1, $2, $3, $4, $5, $6)
       RETURNING id, tenant_id, project_id, user_id, description, hours, logged_date, created_at`,
      [
        body.tenant_id,
        body.project_id,
        body.user_id,
        body.description ?? null,
        body.hours,
        body.logged_date ?? new Date().toISOString().split('T')[0],
      ],
    );
    res.status(201).json({ data: result.rows[0] });
  }),
);

// ─── DELETE /api/v1/time-entries/:id ──────────────────────────────────────────
timeEntriesRouter.delete(
  '/:id',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const tenantId = getTenantId(req);
    const { id } = req.params;
    const result = await pool.query('DELETE FROM time_entries WHERE id = $1 AND tenant_id = $2', [
      id,
      tenantId,
    ]);
    if (result.rowCount === 0) {
      throw new AppError(404, `Time entry ${id} not found`, 'NOT_FOUND');
    }
    res.status(204).send();
  }),
);
