# Related Forms Implementation Plan

> **For agentic workers:** Implement task-by-task. Steps use checkbox syntax.

**Goal:** Persist up to 2 related word forms at capture time and show them after flip in review.

**Architecture:** Extend CaptureCandidate/Word + SQLite JSON column; LLM prompts return relatedForms; ReviewView renders muted list when flipped.

**Tech Stack:** Swift / GRDB / SwiftUI / WordKit

---

### Task 1: Model + normalize helper

- Modify: `Sources/WordKit/Models.swift`
- Test: `Tests/WordKitTests/ModelsTests.swift`

### Task 2: Store column + CRUD

- Modify: `Sources/WordKit/Store.swift` (migrate ADD COLUMN, insert/read/updateDefinition)
- Test: `Tests/WordKitTests/StoreTests.swift`

### Task 3: LLM prompt + parse sanitize

- Modify: `Sources/WordKit/LLMClient.swift`
- Test: `Tests/WordKitTests/LLMClientTests.swift`

### Task 4: Capture insert path wires relatedForms

- Modify: `Sources/WordPal/CaptureViewModel.swift` (and ReminderScheduler define update if needed)

### Task 5: Review UI

- Modify: `Sources/WordPal/ReviewPanel.swift`

### Task 6: Build app
