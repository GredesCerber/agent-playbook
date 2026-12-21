## Lean limits

The user's plan has tight usage limits. These rules take precedence over the model roles above, over "Advisor checkpoints" and over the ECC rule, where they differ.
- **Main chat on Sonnet does the implementation itself.** Delegate to a subagent (it runs on Haiku by default) only mechanical, fully specified edits, and check its diff.
- **Reading:** do small, known reads yourself. Searches, lists and quotes go to `scout`. Use `reader` (Sonnet) only for a long chat or log, a web page or a bug you cannot explain.
- **Advisor (Opus):** at most once per task, before an expensive or hard-to-undo decision or after two failed fix attempts. Not for routine checkpoints, small changes or reviews you can do yourself.
- Start the fewest agents that do the job; do not run agents in parallel unless the parts are truly independent and large.
