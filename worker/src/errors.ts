/** An error whose message is safe to show the user, with the HTTP status to send. */
export class ApiError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

/** The AI service failed; the message is for logs, not the user. */
export class UpstreamError extends Error {
  constructor(message: string, readonly userMessage?: string) {
    super(message);
  }
}
