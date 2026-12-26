/** The time source. Use cases inject it so tests can fix the time instead of waiting. */
export const CLOCK = Symbol('CLOCK');

export interface Clock {
  now(): Date;
}

export const systemClock: Clock = { now: () => new Date() };
