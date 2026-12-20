/**
 * Structured domain errors mapped onto the frozen Error shape
 * ({ code, message }, .contracts/api/openapi.yaml components.schemas.Error).
 * Messages are fixed owner-safe sentences: they never echo submitted
 * emails, tokens, identifiers, or provider payloads (NFR-015, NFR-019).
 */
export class ApiError extends Error {
  readonly statusCode: number;
  readonly code: string;

  constructor(statusCode: number, code: string, message: string) {
    super(message);
    this.name = "ApiError";
    this.statusCode = statusCode;
    this.code = code;
  }
}

export class BadRequestError extends ApiError {
  constructor(message = "The request is invalid.") {
    super(400, "bad_request", message);
    this.name = "BadRequestError";
  }
}

export class UnauthorizedError extends ApiError {
  constructor(message = "Authentication required.") {
    super(401, "unauthorized", message);
    this.name = "UnauthorizedError";
  }
}

export class ForbiddenError extends ApiError {
  constructor(message = "This operation is not available for this account.") {
    super(403, "forbidden", message);
    this.name = "ForbiddenError";
  }
}

export class NotFoundError extends ApiError {
  constructor(message = "Not found.") {
    super(404, "not_found", message);
    this.name = "NotFoundError";
  }
}

export class ConflictError extends ApiError {
  constructor(message = "The current state conflicts with this operation.") {
    super(409, "conflict", message);
    this.name = "ConflictError";
  }
}
