/**
 * App-wide errors only. A use case's own errors (`<Domain>Error`) live in its own file, and the
 * controller maps them to HTTP. No HTTP status here.
 */
export class InternalError extends Error {
  constructor(message: string, options?: ErrorOptions) {
    super(message, options);
    this.name = 'InternalError';
  }
}
