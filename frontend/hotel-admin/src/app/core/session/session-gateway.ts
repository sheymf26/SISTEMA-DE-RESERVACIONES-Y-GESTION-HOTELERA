import { InjectionToken, Signal } from '@angular/core';
import { SessionUser } from '../models/user';

export interface SessionGateway {
  readonly user: Signal<SessionUser | null>;
  readonly mustChangePassword?: Signal<boolean>;
  changePassword?(
    current: string,
    next: string,
    confirmation?: string,
  ): Promise<void>;
  signIn(username: string, password: string): Promise<boolean>;
  signOut(): void | Promise<void>;
}

export const SESSION_GATEWAY = new InjectionToken<SessionGateway>(
  'SESSION_GATEWAY',
);
