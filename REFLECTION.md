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

I used a generative AI tool (Claude Code) throughout this project. It profiled
the raw files; adapted the starter pack's gate, release and repair scripts;
turned my SQL-module notebook loader into `pipeline/load_warehouse.py`; wrote the
weather rules, the `docks_by_year` view, `sql/extracts.sql`,
`pipeline/report_layer.sh` and `build_all.sh`; and drafted the annual report's
analysis sections, `index.md`, the README's handover text, `TOOL-DEFENSE.md`,
the architecture diagram and the presentation slides. I made the decisions:
keeping my own schema, intake rules and ledger as the core of the system and
my "refuse the impossible" warehouse philosophy over the starter pack's; the
intake policies for each delivery; the January to September comparison window;
and the commit-by-commit structure of the work. I reviewed every piece, edited
the report's wording, and checked the build, the clean-clone test and the
broken-handoff test results myself.
