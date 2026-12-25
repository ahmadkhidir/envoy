import { describe, expect, it } from "vitest";
import { mergeSchemaAllOf, type JsonSchema } from "./schema-allof.mjs";

/**
 * C-041..C-043 and C-049..C-050 rev1 advertise projection fields with
 * allOf wrappers. The generator must collapse those wrappers (single and
 * multiple branches) without changing enum/nullable or field ordering rules.
 */
describe("mergeSchemaAllOf", () => {
  const refs: Record<string, JsonSchema> = {
    "Account.json#/properties/displayName": {
      type: "string",
      description: "Personal data. Owner display name.",
    },
    "ApprovalRequest.json": {
      type: "object",
      additionalProperties: false,
      properties: {
        id: { type: "string" },
        status: { type: "string", enum: ["pending", "approved", "denied"] },
      },
      required: ["id", "status"],
    },
  };
  const resolveRef = (ref: string): JsonSchema => {
    const schema = refs[ref];
    if (!schema) throw new Error(`Unknown ref ${ref}`);
    return schema;
  };

  it("collapses a single-branch property allOf and keeps the outer description", () => {
    const merged = mergeSchemaAllOf(
      {
        description: "Transport-only projection.",
        allOf: [{ $ref: "Account.json#/properties/displayName" }],
      },
      "ApprovalRequestRequesterDisplayName",
      resolveRef,
    );

    expect(merged).toEqual({
      type: "string",
      description: "Transport-only projection.",
    });
    expect(merged).not.toHaveProperty("allOf");
    expect(merged).not.toHaveProperty("$ref");
  });

  it("preserves enum values from a single-branch allOf", () => {
    const merged = mergeSchemaAllOf(
      {
        description: "Projection status.",
        allOf: [
          {
            type: "string",
            enum: ["pending", "approved", "denied"],
          },
        ],
      },
      "Status",
      resolveRef,
    );

    expect(merged).toEqual({
      type: "string",
      enum: ["pending", "approved", "denied"],
      description: "Projection status.",
    });
  });

  it("merges multiple object branches: properties, required, additionalProperties", () => {
    const merged = mergeSchemaAllOf(
      {
        description: "ApprovalRequest plus requesterDisplayName.",
        allOf: [
          { $ref: "ApprovalRequest.json" },
          {
            type: "object",
            additionalProperties: false,
            required: ["requesterDisplayName"],
            properties: {
              requesterDisplayName: {
                allOf: [{ $ref: "Account.json#/properties/displayName" }],
              },
            },
          },
        ],
      },
      "ListApprovalRequestsResponseItem",
      resolveRef,
    );

    expect(merged.type).toBe("object");
    expect(merged.additionalProperties).toBe(false);
    expect(merged.required).toEqual(["id", "status", "requesterDisplayName"]);
    expect(Object.keys(merged.properties as JsonSchema)).toEqual([
      "id",
      "status",
      "requesterDisplayName",
    ]);
    expect(merged.description).toBe("ApprovalRequest plus requesterDisplayName.");
  });

  it("combines duplicate property definitions through nested allOf", () => {
    const merged = mergeSchemaAllOf(
      {
        allOf: [
          {
            type: "object",
            properties: { status: { type: "string", enum: ["a", "b"] } },
          },
          {
            type: "object",
            properties: { status: { type: "string", enum: ["b", "c"] } },
          },
        ],
      },
      "DuplicateStatus",
      resolveRef,
    );
    const properties = merged.properties as Record<string, JsonSchema>;
    const status = mergeSchemaAllOf(
      properties.status,
      "DuplicateStatusStatus",
      resolveRef,
    );

    expect(status.enum).toEqual(["b"]);
    expect(status.type).toBe("string");
  });

  it("merges additionalProperties conservatively and items through nested allOf", () => {
    const merged = mergeSchemaAllOf(
      {
        allOf: [
          {
            type: "array",
            additionalProperties: true,
            items: { type: "object", properties: { id: { type: "string" } } },
          },
          {
            type: "array",
            additionalProperties: false,
            items: { type: "object", properties: { name: { type: "string" } } },
          },
        ],
      },
      "ArrayWrapper",
      resolveRef,
    );

    expect(merged.additionalProperties).toBe(false);
    expect(merged.items).toHaveProperty("allOf");
  });

  it("infers object type when branches omit type but define properties", () => {
    const merged = mergeSchemaAllOf(
      {
        allOf: [
          { properties: { id: { type: "string" } }, required: ["id"] },
          { properties: { note: { type: "string" } } },
        ],
      },
      "ImplicitObject",
      resolveRef,
    );

    expect(merged.type).toBe("object");
    expect(Object.keys(merged.properties as JsonSchema)).toEqual(["id", "note"]);
  });

  it("throws on conflicting allOf types and conflicting enums", () => {
    expect(() =>
      mergeSchemaAllOf(
        { allOf: [{ type: "string" }, { type: "integer" }] },
        "Conflict",
        resolveRef,
      ),
    ).toThrow(/Conflicting allOf types/);
    expect(() =>
      mergeSchemaAllOf(
        {
          allOf: [
            { type: "string", enum: ["a"] },
            { type: "string", enum: ["b"] },
          ],
        },
        "Conflict",
        resolveRef,
      ),
    ).toThrow(/Conflicting allOf enums/);
  });

  it("is deterministic across repeated calls", () => {
    const schema: JsonSchema = {
      allOf: [
        { $ref: "ApprovalRequest.json" },
        {
          type: "object",
          properties: {
            requesterDisplayName: {
              allOf: [{ $ref: "Account.json#/properties/displayName" }],
            },
          },
          required: ["requesterDisplayName"],
        },
      ],
    };

    const first = mergeSchemaAllOf(schema, "Determinism", resolveRef);
    const second = mergeSchemaAllOf(schema, "Determinism", resolveRef);
    expect(first).toEqual(second);
    expect(JSON.stringify(first)).toBe(JSON.stringify(second));
  });
});
