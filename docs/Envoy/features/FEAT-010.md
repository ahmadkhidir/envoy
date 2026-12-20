## FEAT-010: Memory controls

**Priority:** P0
**Driver:** Elena
**Effort:** M
**Depends On:** FEAT-003

**User Story:**
As Elena, I want to view, correct, and delete what my personal agent remembers so that wrong or stale details do not carry into future sessions.

**Description:**
The owner can view the confirmed memory their personal agent carries across sessions, correct a remembered detail, and delete a remembered detail. Unconfirmed session content does not become carried memory until the owner confirms it.

**Acceptance Criteria:**
- **Given** confirmed memory exists, **When** the owner opens memory controls, **Then** each remembered detail is shown for review.
- **Given** a remembered detail is wrong, **When** the owner corrects it, **Then** later sessions use the corrected detail.
- **Given** a remembered detail is deleted, **When** a later session starts, **Then** the personal agent no longer uses that detail.

**Edge Cases & Failure States:**
- The owner corrects a detail to an empty value → the correction is refused and the existing detail stays until the owner replaces or deletes it.
- Memory is empty → memory controls show an empty state and no carried detail is invented in later sessions.
- A detail was discussed but never confirmed → it is not carried into a later session as memory.
