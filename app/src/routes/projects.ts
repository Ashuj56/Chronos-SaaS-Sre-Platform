import { Router, Request, Response } from 'express';
import { z } from 'zod';
import { pool } from '../db/pool';
import { AppError, asyncHandler } from '../middleware/errorHandler';

export const projectsRouter = Router();

interface ProjectRow {
  id: string;
  tenant_id: string;
  name: string;
  description: string | null;
  created_at: Date;
  updated_at: Date;
}

// ─── Validation schemas ───────────────────────────────────────────────────────
const CreateProjectSchema = z.object({
  name: z.string().min(1).max(200),
  description: z.string().max(1000).optional(),
  tenant_id: z.string().uuid(),
});

// ─── Helper: extract tenant from header ──────────────────────────────────────
function getTenantId(req: Request): string {
  const tenantId = req.headers['x-tenant-id'] as string | undefined;
  if (!tenantId) throw new AppError(400, 'Missing required header: x-tenant-id', 'MISSING_TENANT');
  return tenantId;
}

// ─── GET /api/v1/projects ─────────────────────────────────────────────────────
projectsRouter.get(
  '/',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const tenantId = getTenantId(req);
    const result = await pool.query<ProjectRow>(
      'SELECT id, name, description, created_at, updated_at FROM projects WHERE tenant_id = $1 ORDER BY created_at DESC',
      [tenantId],
    );
    res.json({ data: result.rows, count: result.rowCount });
  }),
);

// ─── GET /api/v1/projects/:id ─────────────────────────────────────────────────
projectsRouter.get(
  '/:id',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const tenantId = getTenantId(req);
    const { id } = req.params;
    const result = await pool.query<ProjectRow>(
      'SELECT id, name, description, created_at, updated_at FROM projects WHERE id = $1 AND tenant_id = $2',
      [id, tenantId],
    );
    if (result.rowCount === 0) {
      throw new AppError(404, `Project ${id} not found`, 'NOT_FOUND');
    }
    res.json({ data: result.rows[0] });
  }),
);

// ─── POST /api/v1/projects ────────────────────────────────────────────────────
projectsRouter.post(
  '/',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const body = CreateProjectSchema.parse(req.body);
    const result = await pool.query<ProjectRow>(
      `INSERT INTO projects (tenant_id, name, description)
       VALUES ($1, $2, $3)
       RETURNING id, tenant_id, name, description, created_at, updated_at`,
      [body.tenant_id, body.name, body.description ?? null],
    );
    res.status(201).json({ data: result.rows[0] });
  }),
);

// ─── DELETE /api/v1/projects/:id ──────────────────────────────────────────────
projectsRouter.delete(
  '/:id',
  asyncHandler(async (req: Request, res: Response): Promise<void> => {
    const tenantId = getTenantId(req);
    const { id } = req.params;
    const result = await pool.query(
      'DELETE FROM projects WHERE id = $1 AND tenant_id = $2',
      [id, tenantId],
    );
    if (result.rowCount === 0) {
      throw new AppError(404, `Project ${id} not found`, 'NOT_FOUND');
    }
    res.status(204).send();
  }),
);
