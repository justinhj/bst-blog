import argparse
from pathlib import Path

import matplotlib.pyplot as plt
import pandas as pd
import seaborn as sns

CPU_MAPPING = {
    "Intel(R) Core(TM) i5-7500T CPU @ 2.70GHz": "Intel i5-7500T",
    "Apple M1 Pro": "Apple M1 Pro",
    "AMD Ryzen 7 7700X 8-Core Processor": "AMD Ryzen 7 7700X",
    "AMD Ryzen 7 7700X 8-Core Processor 8 16 4501": "AMD Ryzen 7 7700X",
    "Apple M4 Pro": "Apple M4 Pro",
}

CPU_ORDER = [
    "Intel i5-7500T",
    "Apple M1 Pro",
    "AMD Ryzen 7 7700X",
    "Apple M4 Pro",
]

TEST_ORDER = ["Standard", "Sentinel", "Two-Way", "Three-Way"]
TREE_ORDER = ["Random", "Balanced"]
SEARCH_ORDER = ["Successful", "Unsuccessful"]


def load_runs(runs_dir: Path) -> pd.DataFrame:
    csv_files = sorted(runs_dir.glob("*.csv"))
    if not csv_files:
        raise FileNotFoundError(f"No CSV files found in {runs_dir}")

    frames = [pd.read_csv(path) for path in csv_files]
    df = pd.concat(frames, ignore_index=True)

    df["CPU_Short"] = df["cpu"].map(CPU_MAPPING).fillna(df["cpu"])
    df["Tree_Label"] = df["tree_type"].str.capitalize()

    # Keep the latest timestamp if multiple files exist for the same CPU/workload/scenario
    if "timestamp" in df.columns:
        df = df.sort_values("timestamp").drop_duplicates(
            subset=["CPU_Short", "key_type", "key_len", "shared_prefix", "tree_type", "search_type", "test"],
            keep="last",
        )

    return df


def ordered_cpus(series: pd.Series) -> list[str]:
    present = list(series.unique())
    ordered = [c for c in CPU_ORDER if c in present]
    extras = sorted(c for c in present if c not in ordered)
    return ordered + extras


def workload_spec(key_type: str, key_len, shared_prefix) -> tuple[str, str, str]:
    """Return (facet_filename, heatmap_filename, title_suffix)."""
    if key_type == "f32":
        return (
            "f32_facet_grid.png",
            "f32_heatmap.png",
            "f32 Keys",
        )
    kl = int(key_len)
    sp = int(shared_prefix)
    prefix_slug = f"string_pre{sp}" if kl == 64 else f"string_len{kl}_pre{sp}"
    return (
        f"{prefix_slug}_facet_grid.png",
        f"{prefix_slug}_heatmap.png",
        f"{kl}-Byte String Keys (Shared Prefix = {sp}B)",
    )


def plot_facet_grid(
    sub_df: pd.DataFrame,
    metric_col: str,
    metric_label: str,
    title_suffix: str,
    out_path: Path,
) -> None:
    cpus = ordered_cpus(sub_df["CPU_Short"])
    n_elem = int(sub_df["num_elements"].iloc[0])
    n_iter = int(sub_df["num_iterations"].iloc[0])
    n_runs = int(sub_df["num_runs"].iloc[0])

    g = sns.catplot(
        data=sub_df,
        kind="bar",
        x="CPU_Short",
        y=metric_col,
        hue="test",
        order=cpus,
        hue_order=TEST_ORDER,
        col="search_type",
        col_order=SEARCH_ORDER,
        row="Tree_Label",
        row_order=TREE_ORDER,
        palette="Set2",
        height=4.2,
        aspect=1.5,
        sharey=True,
        errorbar=None,
    )

    g.set_axis_labels("CPU", f"{metric_label} (ns/op)")
    g.set_titles(row_template="{row_name} Tree", col_template="{col_name} Search", size=13)

    for ax in g.axes.flat:
        for label in ax.get_xticklabels():
            label.set_rotation(15)
            label.set_ha("right")

    sns.move_legend(
        g,
        "upper center",
        bbox_to_anchor=(0.5, 0.99),
        ncol=len(TEST_ORDER),
        title=None,
        frameon=True,
    )

    g.figure.suptitle(
        f"BST Search Performance — {title_suffix} (N={n_elem:,}, M={n_iter:,}, {n_runs} runs)",
        fontsize=14,
        fontweight="bold",
        y=1.04,
    )
    g.figure.subplots_adjust(top=0.88)
    g.savefig(out_path, dpi=150, bbox_inches="tight")
    plt.close(g.figure)


def plot_heatmap(
    sub_df: pd.DataFrame,
    metric_col: str,
    metric_label: str,
    title_suffix: str,
    out_path: Path,
) -> None:
    cpus = ordered_cpus(sub_df["CPU_Short"])

    pivot_df = sub_df.pivot_table(
        index=["CPU_Short", "test"],
        columns=["Tree_Label", "search_type"],
        values=metric_col,
        aggfunc="first",
    )

    row_index = pd.MultiIndex.from_product([cpus, TEST_ORDER], names=["CPU_Short", "test"])
    col_index = pd.MultiIndex.from_product([["Balanced", "Random"], SEARCH_ORDER], names=["Tree_Label", "search_type"])
    pivot_df = pivot_df.reindex(index=row_index, columns=col_index)

    pivot_df.columns = [f"{tree} Tree\n({search})" for tree, search in pivot_df.columns]
    pivot_df.index = [f"{cpu} ({test})" for cpu, test in pivot_df.index]

    fig, ax = plt.subplots(figsize=(12, 9))
    sns.heatmap(
        pivot_df,
        annot=True,
        fmt=".1f",
        cmap="YlOrRd",
        cbar_kws={"label": f"{metric_label} (ns/op)"},
        ax=ax,
    )

    # Separate CPU groups cleanly with white horizontal dividers
    for boundary in range(len(TEST_ORDER), len(pivot_df), len(TEST_ORDER)):
        ax.axhline(boundary, color="white", linewidth=2.5)

    ax.set_title(f"Benchmark Heatmap ({metric_label}): {title_suffix}", fontsize=15, pad=14)
    ax.set_ylabel("CPU & Search Variant", fontsize=12)
    ax.set_xlabel("Tree Type & Search Type", fontsize=12)
    ax.set_xticklabels(ax.get_xticklabels(), rotation=0)
    plt.tight_layout()
    fig.savefig(out_path, dpi=150, bbox_inches="tight")
    plt.close(fig)


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate BST benchmark charts from results-analysis/runs/*.csv")
    parser.add_argument(
        "--runs-dir",
        type=Path,
        default=Path(__file__).resolve().parent / "runs",
        help="Directory containing per-run CSV files (default: results-analysis/runs)",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path(__file__).resolve().parent,
        help="Directory to save PNG charts (default: results-analysis/)",
    )
    parser.add_argument(
        "--metric",
        choices=["median_ns", "mean_ns"],
        default="median_ns",
        help="Metric column to plot (default: median_ns)",
    )
    args = parser.parse_args()

    sns.set_theme(style="whitegrid")
    df = load_runs(args.runs_dir)
    metric_label = "Median Time" if args.metric == "median_ns" else "Mean Time"

    args.out_dir.mkdir(parents=True, exist_ok=True)

    workloads = df[["key_type", "key_len", "shared_prefix"]].drop_duplicates()
    saved = []
    for _, wl in workloads.iterrows():
        key_type = wl["key_type"]
        key_len = wl["key_len"]
        shared_prefix = wl["shared_prefix"]

        mask = df["key_type"] == key_type
        if pd.isna(key_len):
            mask &= df["key_len"].isna()
        else:
            mask &= df["key_len"] == key_len
        if pd.isna(shared_prefix):
            mask &= df["shared_prefix"].isna()
        else:
            mask &= df["shared_prefix"] == shared_prefix

        sub_df = df[mask].copy()
        facet_name, heatmap_name, title_suffix = workload_spec(key_type, key_len, shared_prefix)

        facet_path = args.out_dir / facet_name
        heatmap_path = args.out_dir / heatmap_name

        plot_facet_grid(sub_df, args.metric, metric_label, title_suffix, facet_path)
        plot_heatmap(sub_df, args.metric, metric_label, title_suffix, heatmap_path)
        saved.extend([facet_name, heatmap_name])

    print("Saved charts: " + ", ".join(saved))


if __name__ == "__main__":
    main()
