# RememberBuy iOS v47 Fixed

Based on the uploaded `RememberBuy-IOS-sideload-debug-v46.zip`.

## Changes in v47

1. **Idempotent shared-to-private conversion**
   - The private list document ID is deterministic for the source shared-list ID and current user.
   - Each copied item receives a deterministic ID derived from the source shared-list and source item IDs.
   - Retrying after a partial failure updates the same documents rather than creating another same-name list or another set of items.
2. **Verify before dissolve**
   - The app reads back the private items and checks both count and document IDs.
   - The original shared list is not dissolved unless the copy has passed verification.
3. **Safer owner dissolve cleanup**
   - Invite, shared item, member, and parent document deletion errors are no longer silently ignored.
   - A cleanup failure leaves the parent shared-list document in place so the operation can be retried.
4. **Shared list metadata**
   - Existing and newly merged shared-list entries now use the shared list's icon name rather than always forcing the collaboration icon.
5. **Confirmed empty private-list snapshots**
   - The listener already rejects cache and pending-write snapshots. Once a server snapshot is accepted, an empty list result is now applied as a real empty state instead of being ignored.

## Validation

- ZIP integrity check: passed.
- Swift parser check (`swiftc -parse` over all Swift source files): passed.
- This environment does not include Xcode/macOS build tooling or a live Firebase project, so a full iOS build, Firestore Security Rules validation, and iOS/Android device test have **not** been performed.

## Important sideload note

This is still a **sideload/debug build**. The v46 project deliberately configures `AppCheckDebugProvider` for sideload testing and may expose a device debug token in the debug UI. Do not distribute this build as a public/App Store/TestFlight release. Before a production release, configure the production App Check provider and remove the debug-token UI.

## Recommended regression test

1. Create a shared list on iOS and add several items.
2. Join from Android and add/edit items on both devices.
3. On the iOS owner device, convert the shared list back to private.
4. Confirm there is exactly one private list and every latest item is present once.
5. Repeat the conversion action after simulating a network interruption during copying; it should reuse the same private list/item IDs.
6. Confirm the shared list is only removed after the private copy has passed read-back verification.
