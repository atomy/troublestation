# Maintenance Guide

Regular maintenance tasks to keep the codebase clean and performant.

---

## Dead Code Cleanup

### Find Unused Scripts
1. **Search for orphaned scripts**: Scripts not attached to any scene
   - In Godot: `Project > Tools > Orphan Resource Explorer` (if available)
   - Manual: Search for `.gd` files and cross-reference with `.tscn` files

2. **Find unused functions**: Search for function definitions and check call sites
   ```
   # Look for functions with no callers
   func _some_function()  # Search project for "some_function(" to verify usage
   ```

3. **Remove commented-out code**: Old code left in comments adds noise
   - Delete rather than comment; git history preserves old versions

### Find Unused Assets
1. Open `Project > Tools > Orphan Resource Explorer`
2. Review assets in `res://assets/` not referenced by any scene or script
3. Check `.import` files for assets that no longer exist

### Find Unused Signals
- Search for `signal ` declarations and verify each has at least one `.connect()` call
- Remove signals that are declared but never emitted or connected

---

## Refactoring Tasks

### Script Organization
- [ ] Functions grouped by purpose (lifecycle, public API, private helpers)
- [ ] `@onready` variables at top of script
- [ ] `@export` variables grouped together
- [ ] Constants at the very top

### Type Safety
- [ ] All function parameters have type hints
- [ ] All function return types specified
- [ ] All variables have explicit types where non-obvious
```gdscript
# Good
func calculate_damage(base: float, multiplier: float) -> float:
    var result: float = base * multiplier
    return result

# Avoid
func calculate_damage(base, multiplier):
    var result = base * multiplier
    return result
```

### Signal Naming
- [ ] Signals use past tense for events that happened: `health_changed`, `module_destroyed`
- [ ] Signals use present tense for requests: `damage_requested`

### Node References
- [ ] Use `%UniqueNodeName` syntax for frequently accessed nodes
- [ ] Avoid long `get_node("../../../SomeNode")` paths
- [ ] Cache node references in `@onready` rather than repeated `get_node()` calls

### Magic Numbers
- [ ] Extract magic numbers to named constants
```gdscript
# Good
const DEBRIS_YIELD := 2
const SPAWN_INTERVAL := 0.4

# Avoid
debris += 2
timer.wait_time = 0.4
```

---

## Performance Checks

### Process Functions
- [ ] `_process()` and `_physics_process()` only contain necessary per-frame logic
- [ ] Disable processing when not needed: `set_process(false)`
- [ ] Avoid allocations (creating objects/arrays) in process loops

### Signal Connections
- [ ] Disconnect signals when nodes are freed (or use `CONNECT_ONE_SHOT` for one-time signals)
- [ ] Avoid connecting the same signal multiple times

### Node Count
- [ ] Check scene tree depth — deeply nested nodes cost more
- [ ] Pool frequently spawned/freed objects (debris, particles) if performance suffers
- [ ] Use `queue_free()` not `free()` for safe deletion

### Draw Calls
- [ ] Combine similar sprites where possible
- [ ] Use CanvasGroup for batching UI elements
- [ ] Check `Debugger > Monitors > Rendering` for draw call count

---

## Scene Cleanup

### Inherited Scenes
- [ ] Remove overridden properties that match the parent (reset to inherited)
- [ ] Check for scenes that should inherit but don't

### Node Naming
- [ ] PascalCase for node names: `SpaceStation`, `DebrisSpawner`
- [ ] Descriptive names: `ModuleContainer` not `Node2D3`
- [ ] Remove default names like `Area2D`, `CollisionShape2D` — rename to purpose

### Scene Structure
- [ ] One script per scene root (avoid multiple scripts on children unless necessary)
- [ ] Scenes are self-contained and reusable
- [ ] Remove test/debug nodes before shipping

---

## Project Settings Audit

### Input Map
- [ ] Remove unused input actions
- [ ] Verify all actions have appropriate default bindings
- [ ] Check for duplicate/conflicting bindings

### Autoloads
- [ ] Only essential singletons are autoloaded
- [ ] Autoloads are lightweight (heavy resources loaded on demand)

### Export Presets
- [ ] Verify export includes all required files
- [ ] Check excluded file patterns (`.md`, `.txt`, test files)

---

## Git Hygiene

### Ignored Files
Ensure `.gitignore` includes:
```
.godot/
*.import
export/
*.translation
```

### Large Files
- [ ] No large binary assets committed (audio, video) — use Git LFS if needed
- [ ] Remove accidentally committed `.godot/` cache files from history

---

## Periodic Review Checklist

Run through these monthly or before major releases:

- [ ] Run Godot's built-in code analyzer: `Project > Tools > GDScript > Analyze`
- [ ] Search for `TODO`, `FIXME`, `HACK` comments and address them
- [ ] Review console for runtime warnings
- [ ] Test on minimum spec hardware
- [ ] Profile with `Debugger > Profiler` for bottlenecks
- [ ] Check for memory leaks: monitor memory in `Debugger > Monitors`
- [ ] Verify all save/load paths work correctly
- [ ] Test game over and restart flow

---

## Quick Commands

```bash
# Find all TODO comments in scripts
grep -r "TODO" scripts/

# Find all print statements (remove before release)
grep -r "print(" scripts/

# List all .gd files
find . -name "*.gd" -type f

# Count lines of code
find scripts -name "*.gd" | xargs wc -l
```

---

## Notes

Add project-specific maintenance notes here:

- 
