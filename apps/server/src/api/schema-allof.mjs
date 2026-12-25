// JSON Schema allOf normalization for the Dart model generator.
// allOf branches are merged into one schema before type/class resolution:
// properties, required, and additionalProperties combine; branch $refs are
// dereferenced through the caller-supplied resolver; enum/nullable metadata
// from the surviving schema is carried through untouched.

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function sameSchema(a, b) {
  return JSON.stringify(a) === JSON.stringify(b);
}

function combineDuplicateSchema(existing, incoming) {
  if (sameSchema(existing, incoming)) return existing;
  // Defer semantics of clashing definitions to a nested allOf, which the
  // caller resolves when it descends into the property/item schema.
  return { allOf: [existing, incoming] };
}

function mergeSchemas(base, branch, context) {
  const out = { ...base };
  delete out.allOf;
  delete out.$ref;

  if (branch.type !== undefined) {
    if (out.type === undefined) {
      out.type = branch.type;
    } else if (out.type !== branch.type) {
      // JSON Schema number includes integer.
      const numeric =
        (out.type === "integer" && branch.type === "number") ||
        (out.type === "number" && branch.type === "integer");
      if (!numeric) {
        throw new Error(
          `Conflicting allOf types for ${context}: ${out.type} and ${branch.type}`,
        );
      }
      out.type = "number";
    }
  }

  if (Array.isArray(branch.enum)) {
    if (!Array.isArray(out.enum)) {
      out.enum = [...branch.enum];
    } else {
      const branchValues = new Set(branch.enum.map((value) => JSON.stringify(value)));
      const intersection = out.enum.filter((value) =>
        branchValues.has(JSON.stringify(value)),
      );
      if (intersection.length === 0) {
        throw new Error(`Conflicting allOf enums for ${context}`);
      }
      out.enum = intersection;
    }
  }

  if (isPlainObject(branch.properties)) {
    const properties = isPlainObject(out.properties) ? { ...out.properties } : {};
    for (const [key, value] of Object.entries(branch.properties)) {
      if (!(key in properties)) {
        properties[key] = value;
      } else {
        properties[key] = combineDuplicateSchema(properties[key], value);
      }
    }
    out.properties = properties;
  }

  if (Array.isArray(branch.required)) {
    const required = Array.isArray(out.required) ? [...out.required] : [];
    for (const key of branch.required) {
      if (!required.includes(key)) required.push(key);
    }
    out.required = required;
  }

  if (branch.additionalProperties !== undefined) {
    if (out.additionalProperties === undefined) {
      out.additionalProperties = branch.additionalProperties;
    } else if (
      out.additionalProperties === false ||
      branch.additionalProperties === false
    ) {
      out.additionalProperties = false;
    } else if (out.additionalProperties === true) {
      out.additionalProperties = branch.additionalProperties;
    } else if (branch.additionalProperties === true) {
      // Keep the more specific schema from base.
    } else if (!sameSchema(out.additionalProperties, branch.additionalProperties)) {
      out.additionalProperties = combineDuplicateSchema(
        out.additionalProperties,
        branch.additionalProperties,
      );
    }
  }

  if (branch.items !== undefined) {
    if (out.items === undefined) {
      out.items = branch.items;
    } else if (!sameSchema(out.items, branch.items)) {
      out.items = combineDuplicateSchema(out.items, branch.items);
    }
  }

  if (branch.description !== undefined && out.description === undefined) {
    out.description = branch.description;
  }

  const handled = new Set([
    "$ref",
    "allOf",
    "type",
    "enum",
    "properties",
    "required",
    "additionalProperties",
    "items",
    "description",
  ]);
  for (const [key, value] of Object.entries(branch)) {
    if (handled.has(key) || key in out) continue;
    out[key] = value;
  }
  return out;
}

function resolveForMerge(schema, context, resolveRef, seen) {
  if (!isPlainObject(schema)) {
    throw new Error(`Expected a schema object for ${context}`);
  }
  const own = { ...schema };
  const branches = own.allOf;
  delete own.allOf;
  if (branches !== undefined && !Array.isArray(branches)) {
    throw new Error(`allOf must be an array for ${context}`);
  }
  const ref = own.$ref;
  delete own.$ref;

  let out = own;
  if (ref !== undefined) {
    if (typeof ref !== "string") {
      throw new Error(`allOf $ref must be a string for ${context}`);
    }
    if (seen.has(ref)) {
      throw new Error(`Circular allOf $ref for ${context}: ${ref}`);
    }
    const nextSeen = new Set(seen);
    nextSeen.add(ref);
    const target = resolveForMerge(resolveRef(ref), context, resolveRef, nextSeen);
    out = mergeSchemas(out, target, context);
  }
  for (const branch of branches ?? []) {
    const resolved = resolveForMerge(branch, context, resolveRef, seen);
    out = mergeSchemas(out, resolved, context);
  }
  if (out.type === undefined && isPlainObject(out.properties)) out.type = "object";
  if (out.type === undefined && out.items !== undefined) out.type = "array";
  return out;
}

/**
 * Normalize a schema's allOf branches into a single schema. A schema without
 * allOf is returned as-is; a single-branch allOf (for example a $ref wrapper
 * with its own description) collapses to the resolved branch plus outer
 * metadata.
 */
export function mergeSchemaAllOf(schema, context, resolveRef) {
  if (!isPlainObject(schema)) {
    throw new Error(`Expected a schema object for ${context}`);
  }
  if (!Array.isArray(schema.allOf)) return schema;
  if (schema.allOf.length === 0) {
    const out = { ...schema };
    delete out.allOf;
    if (out.type === undefined && isPlainObject(out.properties)) out.type = "object";
    return out;
  }
  return resolveForMerge(schema, context, resolveRef, new Set());
}
