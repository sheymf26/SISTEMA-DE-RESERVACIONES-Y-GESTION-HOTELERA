import { DestroyRef, Injectable, InjectionToken, computed, effect, inject, signal, untracked } from '@angular/core';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';
import { NotificationsApiService } from '../notifications/notifications-api.service';

export const KITCHEN_AUDIO_CONTEXT = new InjectionToken<() => AudioContext>('KITCHEN_AUDIO_CONTEXT', { providedIn: 'root', factory: () => () => new AudioContext() });
export const KITCHEN_ALERT_INTERVAL = 8000;
export const KITCHEN_MUTE_MS = 120000;

@Injectable({ providedIn: 'root' })
export class KitchenAlertsService {
  readonly notifications = inject(NotificationsApiService);
  private readonly session = inject(SESSION_GATEWAY);
  private readonly createAudio = inject(KITCHEN_AUDIO_CONTEXT);
  private audio: AudioContext | null = null;
  private nodes: OscillatorNode[] = [];
  private generation = 0;
  private owner: string | undefined;
  readonly enabled = signal(false);
  readonly blocked = signal(false);
  readonly volume = signal(50);
  readonly mutedUntil = signal(0);
  readonly now = signal(Date.now());
  readonly pending = computed(() => this.notifications.count('cocina'));
  readonly eligible = computed(() => this.session.user()?.permissions?.some(p => p.modulo === 'COCINA' && p.puedeVer) ?? false);
  readonly muted = computed(() => this.mutedUntil() > this.now());
  readonly secondsMuted = computed(() => Math.max(0, Math.ceil((this.mutedUntil() - this.now()) / 1000)));
  readonly ringing = computed(() => this.eligible() && this.enabled() && !this.blocked() && !this.muted() && this.volume() > 0 && this.pending() > 0);

  constructor() {
    const destroy = inject(DestroyRef);
    const clock = setInterval(() => this.now.set(Date.now()), 1000);
    effect(onCleanup => {
      if (!this.ringing()) return;
      untracked(() => this.beep());
      const timer = setInterval(() => this.beep(), KITCHEN_ALERT_INTERVAL);
      onCleanup(() => { clearInterval(timer); this.stopBeep(); });
    });
    effect(() => {
      const user = this.session.user()?.id;
      if (user !== this.owner || !user || !this.eligible()) untracked(() => this.disable());
      this.owner = user;
    });
    destroy.onDestroy(() => { clearInterval(clock); this.disable(); });
  }
  async enable(): Promise<void> {
    if (!this.eligible()) return;
    const generation = ++this.generation;
    try {
      this.audio ??= this.createAudio();
      const audio = this.audio;
      // Se ejecuta desde un botón del usuario. No se intenta eludir la política de reproducción automática.
      await audio.resume();
      if (generation !== this.generation) return;
      this.blocked.set(audio.state !== 'running');
      this.enabled.set(audio.state === 'running');
      audio.onstatechange = () => { if (this.audio === audio && this.enabled()) this.blocked.set(audio.state !== 'running'); };
      if (audio.state === 'running' && this.pending() === 0) this.beep(); // prueba corta de activación
    } catch { if (generation === this.generation) { this.blocked.set(true); this.enabled.set(false); } }
  }
  setVolume(value: number) { this.volume.set(Math.min(100, Math.max(0, Number.isFinite(value) ? value : 50))); if (this.volume() === 0) this.stopBeep(); }
  mute() { this.now.set(Date.now()); this.mutedUntil.set(Date.now() + KITCHEN_MUTE_MS); this.stopBeep(); }
  unmute() { this.mutedUntil.set(0); }
  disable() {
    ++this.generation; this.enabled.set(false); this.blocked.set(false); this.mutedUntil.set(0); this.stopBeep();
    const audio = this.audio; this.audio = null;
    if (audio) { audio.onstatechange = null; void audio.close().catch(() => {}); }
  }
  private stopBeep() { for (const node of this.nodes) { try { node.stop(); node.disconnect(); } catch { /* ya terminó */ } } this.nodes = []; }
  private beep() {
    const audio = this.audio;
    if (!audio || audio.state !== 'running' || this.volume() === 0 || this.muted()) return;
    this.stopBeep();
    try {
      const start = audio.currentTime;
      for (const [i, hz] of [660, 880, 660].entries()) {
        const osc = audio.createOscillator(); const gain = audio.createGain();
        osc.type = 'sine'; osc.frequency.value = hz;
        gain.gain.setValueAtTime(0, start + i * .23);
        gain.gain.linearRampToValueAtTime(this.volume() / 100 * .18, start + i * .23 + .02);
        gain.gain.linearRampToValueAtTime(0, start + i * .23 + .18);
        osc.connect(gain); gain.connect(audio.destination);
        osc.onended = () => { osc.disconnect(); gain.disconnect(); this.nodes = this.nodes.filter(n => n !== osc); };
        this.nodes.push(osc); osc.start(start + i * .23); osc.stop(start + i * .23 + .2);
      }
    } catch { this.stopBeep(); this.blocked.set(true); }
  }
}
