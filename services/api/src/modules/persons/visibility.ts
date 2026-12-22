import type { FastifyRequest } from 'fastify';
import { allowedGroups, canSeeRestricted, requireUser } from '../../plugins/auth.js';
import type { AppContext, GroupCode } from '../../types.js';
import type { Visibility } from './repo.js';

export function visibilityFor(ctx: AppContext, req: FastifyRequest, groups?: GroupCode[]): Visibility {
  const user = requireUser(req);
  return { groupIds: allowedGroups(ctx, user, groups), restricted: canSeeRestricted(user) };
}
