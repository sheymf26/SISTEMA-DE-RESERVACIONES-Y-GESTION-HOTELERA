export type Role = string;

export interface SessionUser {
  readonly permissions?: readonly { modulo: string; puedeVer: boolean; puedeEditar?: boolean; puedeAnular?: boolean }[];
  readonly id: string;
  readonly username: string;
  readonly firstName: string;
  readonly photoUrl?: string | null;
  readonly roles: readonly Role[];
  readonly roleLabel: string;
}
