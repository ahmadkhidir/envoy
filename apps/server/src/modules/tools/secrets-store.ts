/**
 * Secrets Store abstraction (architecture.md, NFR-015, NFR-034).
 *
 * Provider tokens, refresh tokens, and other credential values live
 * only behind this seam keyed by an opaque secretReference. The
 * relational schema stores only the reference. Tools read a secret
 * only for the owning owner's action, and disconnect/revocation deletes
 * it immediately.
 *
 * The in-memory implementation backs offline tests and single-process
 * beta runs; a managed key-value store can be injected through the same
 * interface without touching callers.
 */

export interface StoredProviderTokens {
  provider: "google" | "microsoft";
  accessToken: string;
  refreshToken?: string;
  tokenType?: string;
  scope?: string;
  expiresAt?: string;
  idToken?: string;
  /** Opaque provider account identity captured during connect. */
  externalAccountId?: string;
  label?: string;
}

export interface SecretsStore {
  put(reference: string, value: unknown): Promise<void>;
  get<T = unknown>(reference: string): Promise<T | null>;
  delete(reference: string): Promise<void>;
  has(reference: string): Promise<boolean>;
}

/** Deep-enough copy so callers cannot mutate stored credentials. */
function cloneValue<T>(value: T): T {
  if (typeof value === "string") return value;
  return JSON.parse(JSON.stringify(value)) as T;
}

export class InMemorySecretsStore implements SecretsStore {
  private readonly entries = new Map<string, string>();

  async put(reference: string, value: unknown): Promise<void> {
    this.entries.set(reference, JSON.stringify(value));
  }

  async get<T = unknown>(reference: string): Promise<T | null> {
    const raw = this.entries.get(reference);
    if (raw === undefined) return null;
    return cloneValue(JSON.parse(raw) as T);
  }

  async delete(reference: string): Promise<void> {
    this.entries.delete(reference);
  }

  async has(reference: string): Promise<boolean> {
    return this.entries.has(reference);
  }
}

/** Opaque server-derived secret reference; never a credential value. */
export function createSecretReference(): string {
  return `secret:${crypto.randomUUID()}`;
}

const defaultStores = new WeakMap<object, SecretsStore>();

/**
 * Default Secrets Store scope: one in-memory store per CoreStore
 * instance, shared by the Core Service and the in-process orchestrator
 * helpers wired with the same store (tests and single-process runs).
 */
export function getDefaultSecretsStore(scope: object): SecretsStore {
  const existing = defaultStores.get(scope);
  if (existing) return existing;
  const created = new InMemorySecretsStore();
  defaultStores.set(scope, created);
  return created;
}

/**
 * File-backed Secrets Store for multi-process local runs (HTTP process
 * and worker process sharing one store). Values stay outside the
 * Relational Store schema; file permissions restrict access to the
 * service user. A managed key-value store implements this same seam in
 * deployment.
 */
export class FileSecretsStore implements SecretsStore {
  private cache: Record<string, string> | null = null;

  constructor(private readonly filePath: string) {}

  private async load(): Promise<Record<string, string>> {
    if (this.cache) return this.cache;
    try {
      const fs = await import("node:fs/promises");
      const raw = await fs.readFile(this.filePath, "utf8");
      const parsed: unknown = JSON.parse(raw);
      this.cache =
        typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)
          ? (parsed as Record<string, string>)
          : {};
    } catch {
      this.cache = {};
    }
    return this.cache;
  }

  private async save(data: Record<string, string>): Promise<void> {
    const fs = await import("node:fs/promises");
    const path = await import("node:path");
    await fs.mkdir(path.dirname(this.filePath), { recursive: true });
    const temp = `${this.filePath}.${process.pid}.tmp`;
    await fs.writeFile(temp, JSON.stringify(data), { mode: 0o600 });
    await fs.rename(temp, this.filePath);
    this.cache = data;
  }

  async put(reference: string, value: unknown): Promise<void> {
    const data = { ...(await this.load()) };
    data[reference] = JSON.stringify(value);
    await this.save(data);
  }

  async get<T = unknown>(reference: string): Promise<T | null> {
    const raw = (await this.load())[reference];
    if (raw === undefined) return null;
    return cloneValue(JSON.parse(raw) as T);
  }

  async delete(reference: string): Promise<void> {
    const data = { ...(await this.load()) };
    if (!(reference in data)) return;
    delete data[reference];
    await this.save(data);
  }

  async has(reference: string): Promise<boolean> {
    return reference in (await this.load());
  }
}

export function createSecretsStoreFromEnv(
  env: Record<string, string | undefined>,
): SecretsStore {
  const path = env["SECRETS_STORE_PATH"]?.trim();
  return path ? new FileSecretsStore(path) : new InMemorySecretsStore();
}
