import { describe, expect, it } from 'vitest';
import { slugifyGroupCode } from '../../src/lib/group-code.js';
import { GroupsParam } from '../../src/lib/pagination.js';
import { SetGroupsBody } from '../../src/modules/persons/schemas.js';

describe('slugifyGroupCode (grupos con nombre, 0016)', () => {
  it('convierte el nombre visible en el código estable', () => {
    expect(slugifyGroupCode('Estudiantes')).toBe('ESTUDIANTES');
    expect(slugifyGroupCode('Profesores 2026')).toBe('PROFESORES-2026');
    expect(slugifyGroupCode('José María')).toBe('JOSE-MARIA');
    expect(slugifyGroupCode('  Grupo   Ñandú  ')).toBe('GRUPO-NANDU');
  });

  it('limita la longitud y limpia guiones de los bordes', () => {
    const code = slugifyGroupCode('--' + 'a'.repeat(60) + '--');
    expect(code.length).toBeLessThanOrEqual(31);
    expect(code).toMatch(/^[A-Z0-9][A-Z0-9_-]{0,30}$/);
    expect(code.endsWith('-')).toBe(false);
  });

  it('devuelve vacío si no hay letras ni dígitos', () => {
    expect(slugifyGroupCode('*** ---')).toBe('');
    expect(slugifyGroupCode('')).toBe('');
  });
});

describe('GroupsParam con grupos con nombre', () => {
  it('acepta orígenes y nombres en la misma lista, sin duplicar', () => {
    expect(GroupsParam.parse('A')).toEqual(['A']);
    expect(GroupsParam.parse('ESTUDIANTES,B')).toEqual(['ESTUDIANTES', 'B']);
    expect(GroupsParam.parse('B,B')).toEqual(['B']);
  });

  it('rechaza minúsculas, espacios y listas vacías', () => {
    expect(() => GroupsParam.parse('estudiantes')).toThrow();
    expect(() => GroupsParam.parse('A, B')).toThrow();
    expect(() => GroupsParam.parse('')).toThrow();
  });
});

describe('membresías: el grupo con nombre acompaña a un origen A/B', () => {
  it('acepta ESTUDIANTES junto a B', () => {
    expect(SetGroupsBody.parse({ groups: ['B', 'ESTUDIANTES'] }).groups)
      .toEqual(['B', 'ESTUDIANTES']);
  });

  it('rechaza un grupo con nombre sin origen', () => {
    expect(() => SetGroupsBody.parse({ groups: ['ESTUDIANTES'] })).toThrow(/grupo de origen/);
  });
});
