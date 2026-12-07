export interface NormalizedGatewayError {
  error: {
    code: string;
    message: string;
    retryable: boolean;
    correlation_id: string;
    provider_id?: string;
    details?: Record<string, unknown>;
  };
}

export class GatewayError extends Error {
  constructor(
    public readonly statusCode: number,
    public readonly code: string,
    message: string,
    public readonly retryable: boolean = false,
    public readonly providerId?: string,
    public readonly details?: Record<string, unknown>,
  ) {
    super(message);
    this.name = 'GatewayError';
  }
}

export class UnifiedErrorHandler {
  static toResponse(err: unknown, correlationId: string): Response {
    if (err instanceof GatewayError) {
      const body: NormalizedGatewayError = {
        error: {
          code: err.code,
          message: UnifiedErrorHandler.redactSecrets(err.message),
          retryable: err.retryable,
          correlation_id: correlationId,
          ...(err.providerId ? { provider_id: err.providerId } : {}),
          ...(err.details ? { details: err.details } : {}),
        },
      };
      return new Response(JSON.stringify(body), {
        status: err.statusCode,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'x-correlation-id': correlationId,
          'cache-control': 'no-store',
        },
      });
    }

    const body: NormalizedGatewayError = {
      error: {
        code: 'INTERNAL_GATEWAY_ERROR',
        message: 'An unexpected gateway error occurred.',
        retryable: false,
        correlation_id: correlationId,
      },
    };
    return new Response(JSON.stringify(body), {
      status: 500,
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'x-correlation-id': correlationId,
        'cache-control': 'no-store',
      },
    });
  }

  /**
   * Ensures no provider API key pattern or Bearer token ever leaks in error messages.
   */
  static redactSecrets(input: string): string {
    return input
      .replace(/AIza[0-9A-Za-z\-_]{20,}/g, '[REDACTED_KEY]')
      .replace(/gsk_[0-9A-Za-z]{20,}/g, '[REDACTED_KEY]')
      .replace(/sk-or-v1-[0-9A-Za-z]{20,}/g, '[REDACTED_KEY]')
      .replace(/Bearer\s+[0-9A-Za-z\-_.=]{12,}/gi, 'Bearer [REDACTED]');
  }
}
