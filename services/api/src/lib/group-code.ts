/**
 * Código estable para un grupo de personas con nombre libre.
 *
 * «Estudiantes» → `ESTUDIANTES`; «Profesores 2026» → `PROFESORES-2026`;
 * «José María» → `JOSE-MARIA`. Devuelve '' si el nombre no contiene ninguna
 * letra o dígito válido. El código resultante cumple la restricción de
 * `directory.person_groups.code` (migración 0016):
 * `^[A-Z0-9][A-Z0-9_-]{0,30}$`.
 */
export function slugifyGroupCode(name: string): string {
  const base = name
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toUpperCase()
    .replace(/[^A-Z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
  return base.slice(0, 31).replace(/-+$/g, '');
}
