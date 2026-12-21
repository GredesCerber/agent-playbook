## Advisor checkpoints

Consult the `advisor` at these checkpoints. They are the rule, not a suggestion:
1. **Before carrying out a plan** that touches more than 3 files, or a data model, an API, the architecture or a choice between approaches. Orient first (read the code), then ask, before the approach sets: its first call adds the most.
2. **After the first failed fix attempt**, before the second one.
3. **When the user says it still does not work** ("still broken", "again"), before the next attempt.
4. **Before reporting done** a change of about 200+ lines, or one touching sign-in, secrets, data, migrations or deployment. Save the diff to a file first and give its path.

Usually 1-3 calls per task. Skip it for one-file edits, quick questions and short reactive fixes.
