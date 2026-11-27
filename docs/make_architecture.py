#!/usr/bin/env python3
"""Draw docs/architecture.png and docs/architecture.svg: every stage of
build_all.sh, the tool that owns it, and every file that crosses a stage
boundary. Re-run after changing the pipeline:  python docs/make_architecture.py
"""
from pathlib import Path

import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch

OUT = Path(__file__).resolve().parent
TOOLS = {  # fixed categorical order; every box also prints its tool name
    "Bash":        "#2a78d6",
    "Python":      "#eb6834",
    "SQL":         "#1baf7a",
    "R + Quarto":  "#eda100",
    "Git + Pages": "#e87ba4",
}
INK, MUTED, SURFACE = "#1f1f1e", "#5f5e58", "#fcfcfb"


def tint(hex_color, amount=0.82):
    r, g, b = (int(hex_color[i:i + 2], 16) for i in (1, 3, 5))
    mix = lambda c: int(c + (255 - c) * amount)
    return f"#{mix(r):02x}{mix(g):02x}{mix(b):02x}"


fig, ax = plt.subplots(figsize=(16, 9), dpi=150)
fig.patch.set_facecolor(SURFACE)
ax.set_facecolor(SURFACE)
ax.set_xlim(0, 16)
ax.set_ylim(0, 9)
ax.axis("off")


def stage(x, y, w, h, tool, title, lines):
    col = TOOLS[tool]
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.12",
                                fc=tint(col), ec=col, lw=2))
    ax.text(x + 0.15, y + h - 0.22, tool.upper(), fontsize=8.5, fontweight="bold",
            color=INK, va="top")
    ax.text(x + 0.15, y + h - 0.55, title, fontsize=11.5, fontweight="bold", color=INK, va="top")
    ax.text(x + 0.15, y + h - 0.95, "\n".join(lines), fontsize=8.6, color=INK, va="top",
            linespacing=1.35)


def files(x, y, text, ha="center"):
    ax.text(x, y, text, fontsize=8.2, color=MUTED, ha=ha, va="center", style="italic",
            linespacing=1.3)


def arrow(x0, y0, x1, y1, rad=0.0):
    ax.add_patch(FancyArrowPatch((x0, y0), (x1, y1), arrowstyle="-|>", mutation_scale=14,
                                 lw=1.4, color=MUTED, connectionstyle=f"arc3,rad={rad}"))


# title and orchestrator band
ax.text(0.3, 8.65, "Ride Knox: one command, one system", fontsize=18, fontweight="bold", color=INK)
ax.text(0.3, 8.25, "./build_all.sh runs stages 0-8 in order; any failing stage stops every stage after it.",
        fontsize=10.5, color=MUTED)

# raw inputs
ax.add_patch(FancyBboxPatch((0.3, 4.95), 2.3, 2.6, boxstyle="round,pad=0.02,rounding_size=0.12",
                            fc="white", ec=MUTED, lw=1.2, ls="--"))
ax.text(0.45, 7.35, "RAW FILES (DATA_DIR)", fontsize=8.5, fontweight="bold", color=INK, va="top")
ax.text(0.45, 7.0, "never modified,\nnever committed\n\n7 trip deliveries\nstations.xlsx\nstations_2026.xlsx\nweather_knoxville_daily.csv",
        fontsize=8.6, color=INK, va="top", linespacing=1.35)

# row 1: intake
stage(3.2, 5.2, 2.95, 2.1, "Bash", "0-1  Preflight + deliver",
      ["tools and files present", "old build products removed", "COPIES into incoming/"])
stage(6.7, 5.2, 2.9, 2.1, "Bash", "2  Intake gate + policy",
      ["header contract, row floor,", "malformed + duplicate checks", "Sept original: quarantined", "October: released (policy)"])
stage(10.4, 5.2, 2.6, 2.1, "Bash", "3  Repair",
      ["August: 45 rows fixed (sed)", "row counts must not change", "severed October row kept"])
arrow(2.65, 6.25, 3.15, 6.25)
arrow(6.2, 6.25, 6.65, 6.25)
arrow(9.65, 6.25, 10.35, 6.25)
files(6.42, 7.55, "incoming/*.csv")
files(10.0, 7.55, "accepted/  quarantine/\ngate_receipts.csv")
files(13.75, 7.6, "staging/*.csv\nprepare_receipts.csv")

# row 2: warehouse -> report -> site
stage(12.9, 1.75, 2.8, 2.6, "Python", "4  Load warehouse",
      ["load_warehouse.py runs", "sql/schema.sql + sql/load.sql:", "11 ordered rules, every row", "labelled; weather audited;", "dies if a file does not close"])
stage(9.35, 1.75, 2.75, 2.6, "SQL", "5  Reporting layer",
      ["report_trips: the one", "definition of a reportable trip", "docks_by_year: each year's", "own docks", "extracts.sql -> out/"])
stage(5.85, 1.75, 2.7, 2.6, "R + Quarto", "6  Report",
      ["annual_report.qmd reads", "out/ and nothing else", "(no out/ = no report)", "lm() with weather +", "calendar controls"])
stage(2.4, 1.75, 2.65, 2.6, "Git + Pages", "7  Publish",
      ["annual_report.html +", "annual_report_figs/", "committed on purpose", "(the one generated release)", "index.md links it"])
arrow(13.6, 5.15, 14.3, 4.4, rad=-0.25)
arrow(12.85, 3.05, 12.15, 3.05)
arrow(9.3, 3.05, 8.6, 3.05)
arrow(5.8, 3.05, 5.1, 3.05)
files(14.3, 1.25, "ledger:\nout/system_reconciliation.csv")
files(12.5, 1.25, "ride_knox_wh.db\n(views read it)")
files(8.95, 1.25, "out/*.csv  (6 extracts)")
files(5.45, 1.25, "report/annual_report.html\nreport/figs/*.png")
ax.text(0.35, 3.05, "GitHub\nPages\nsite", fontsize=10.5, fontweight="bold", color=INK,
        ha="left", va="center")
arrow(2.35, 3.05, 1.25, 3.05)

# stage 8 + legend
ax.text(0.3, 0.45, "8  Summary: out/build_summary.txt (gate verdicts, ledger per file, warehouse counts, stage times) "
        "+ logs/build_<time>.log", fontsize=9.5, color=INK)
lx = 9.0
for i, (tool, col) in enumerate(TOOLS.items()):
    ax.add_patch(FancyBboxPatch((lx + i * 1.45, 8.62), 0.22, 0.22, boxstyle="round,pad=0,rounding_size=0.04",
                                fc=tint(col), ec=col, lw=1.6))
    ax.text(lx + i * 1.45 + 0.3, 8.73, tool, fontsize=8.5, color=INK, va="center")

for ext in ("png", "svg"):
    fig.savefig(OUT / f"architecture.{ext}", facecolor=SURFACE, bbox_inches="tight")
print("wrote", OUT / "architecture.png", "and", OUT / "architecture.svg")
