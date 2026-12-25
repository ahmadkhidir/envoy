export type JsonSchema = Record<string, unknown>;

export function mergeSchemaAllOf(
  schema: JsonSchema,
  context: string,
  resolveRef: (ref: string) => JsonSchema,
): JsonSchema;
