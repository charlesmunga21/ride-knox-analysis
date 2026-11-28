# Reflection and AI disclosure

## Reflection

The most fragile handoff in my system is the one between the Bash repair stage
and the Python loader, where the rows `awk` counts in each staged file must be
exactly the rows pandas reads. It is fragile because it depends on knowing the
vendor's defects in advance: the `sed` repair fixes the one broken station name
we have seen, so the first thing that would break it is a new formatting defect,
such as a different station name with a comma in it or a quoted field. When that
happens the build stops at the loader instead of loading wrong numbers, which is
the right failure, but it still stops the whole system until someone writes a new
rule. Wiring the five tools together taught me that most of the engineering
effort in a real data team goes into the boundaries between tools, checking that
each stage received exactly what the last one sent, rather than into the
analysis at the end.

## AI disclosure

I used a generative AI tool (Claude Code and VS code copilot) in this project. These tools
were useful for developing the handoff designs and troubleshooting errors at the tool boundary.
Specifically, reveiwing code snippets and adopting my existing course projects to the provided
final project starter pack. The decisions to keep my own schema, intake rules and ledger as the 
core of the system and the intake policies for each delivery are my own. I reviewed every piece 
of the design and made the decision to publish.
