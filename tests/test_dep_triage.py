import importlib.util
import sys
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path


SCRIPT_PATH = Path(__file__).parent.parent / "stow/dot-local/bin/dep-triage"
SPEC = importlib.util.spec_from_loader("dep_triage", SourceFileLoader("dep_triage", str(SCRIPT_PATH)))
assert SPEC is not None and SPEC.loader is not None
dep_triage = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = dep_triage
SPEC.loader.exec_module(dep_triage)


def make_pr(
    *,
    repo: str = "thermondo/example",
    number: int = 1,
    package_key: str = "package",
    patch_type: str = "patch",
    check_summary=None,
    approved_by_viewer: bool = False,
    auto_merge_enabled: bool = False,
    merge_state_status: str = "CLEAN",
):
    return dep_triage.PullRequest(
        repo=repo,
        number=number,
        title=package_key,
        url="https://example.test/pr",
        author="dependabot[bot]",
        body="",
        requested_for_review=True,
        seen_in_reviewed_search=False,
        approved_by_viewer=approved_by_viewer,
        package_display=package_key,
        package_key=package_key,
        source_version="1.0.0",
        target_version="1.0.1",
        patch_type=patch_type,
        check_summary=check_summary or dep_triage.CheckSummary(),
        merge_state_status=merge_state_status,
        mergeable="MERGEABLE",
        auto_merge_enabled=auto_merge_enabled,
        head_ref_oid="",
    )


class SortPullRequestsTests(unittest.TestCase):
    def test_orders_by_severity_then_package(self):
        prs = [
            make_pr(package_key="z", patch_type="patch"),
            make_pr(package_key="a", patch_type="major"),
            make_pr(package_key="b", patch_type="minor"),
        ]

        self.assertEqual(
            [pr.package_key for pr in dep_triage.sort_pull_requests(prs, "severity")],
            ["a", "b", "z"],
        )

    def test_orders_by_check_status(self):
        prs = [
            make_pr(package_key="ok"),
            make_pr(package_key="pending", check_summary=dep_triage.CheckSummary(pending=1)),
            make_pr(package_key="failed", check_summary=dep_triage.CheckSummary(failed=1)),
        ]

        self.assertEqual(
            [pr.package_key for pr in dep_triage.sort_pull_requests(prs, "checks")],
            ["failed", "pending", "ok"],
        )

    def test_flattens_group_members_and_single_prs(self):
        grouped = make_pr(package_key="grouped")
        single = make_pr(package_key="single")
        entries = [dep_triage.Group("grouped", "grouped", "1.0.1", "patch", [grouped]), single]

        self.assertEqual(dep_triage.flatten_entries(entries), [grouped, single])


class DepTriageAppSortModeTests(unittest.TestCase):
    def test_cycles_all_sort_modes(self):
        app = dep_triage.DepTriageApp("viewer", [], [])

        self.assertEqual(app.sort_mode, "package")
        for expected in ("severity", "checks", "repo", "package"):
            app.cycle_sort_mode()
            self.assertEqual(app.sort_mode, expected)

    def test_flattens_non_package_modes(self):
        grouped = make_pr(repo="thermondo/b", package_key="grouped")
        single = make_pr(repo="thermondo/a", package_key="single")
        app = dep_triage.DepTriageApp(
            "viewer",
            [dep_triage.Group("grouped", "grouped", "1.0.1", "patch", [grouped]), single],
            [],
        )
        app.sort_mode = "repo"

        self.assertEqual([row.pr for row in app.build_visible_rows()], [single, grouped])


class WaitingPRTests(unittest.TestCase):
    def test_is_waiting_when_approved_and_blocked(self):
        pr = make_pr(approved_by_viewer=True, merge_state_status="BLOCKED")
        self.assertTrue(pr.is_waiting)

    def test_is_waiting_when_auto_merge_and_blocked(self):
        pr = make_pr(auto_merge_enabled=True, merge_state_status="BLOCKED")
        self.assertTrue(pr.is_waiting)

    def test_is_waiting_when_approved_and_behind(self):
        pr = make_pr(approved_by_viewer=True, merge_state_status="BEHIND")
        self.assertTrue(pr.is_waiting)

    def test_not_waiting_when_clean(self):
        pr = make_pr(approved_by_viewer=True, merge_state_status="CLEAN")
        self.assertFalse(pr.is_waiting)

    def test_not_waiting_when_unapproved(self):
        pr = make_pr(approved_by_viewer=False, auto_merge_enabled=False, merge_state_status="BLOCKED")
        self.assertFalse(pr.is_waiting)


class GroupWaitingTests(unittest.TestCase):
    def test_group_all_waiting(self):
        prs = [
            make_pr(package_key="a", approved_by_viewer=True, merge_state_status="BLOCKED"),
            make_pr(package_key="b", auto_merge_enabled=True, merge_state_status="BEHIND"),
        ]
        group = dep_triage.Group("pkg", "pkg", "1.0.1", "patch", prs)
        self.assertTrue(group.all_waiting)
        self.assertTrue(group.any_waiting)

    def test_group_some_waiting(self):
        prs = [
            make_pr(package_key="a", approved_by_viewer=True, merge_state_status="BLOCKED"),
            make_pr(package_key="b"),  # not waiting
        ]
        group = dep_triage.Group("pkg", "pkg", "1.0.1", "patch", prs)
        self.assertFalse(group.all_waiting)
        self.assertTrue(group.any_waiting)

    def test_group_none_waiting(self):
        prs = [make_pr(package_key="a"), make_pr(package_key="b")]
        group = dep_triage.Group("pkg", "pkg", "1.0.1", "patch", prs)
        self.assertFalse(group.all_waiting)
        self.assertFalse(group.any_waiting)


class CheckboxIconTests(unittest.TestCase):
    def test_checkbox_icon_waiting(self):
        app = dep_triage.DepTriageApp("viewer", [], [])
        self.assertEqual(app.checkbox_icon(False, waiting=True), dep_triage.ICON_CHECKBOX_WAITING)

    def test_checkbox_icon_waiting_overrides_selected(self):
        app = dep_triage.DepTriageApp("viewer", [], [])
        self.assertEqual(app.checkbox_icon(True, waiting=True), dep_triage.ICON_CHECKBOX_WAITING)


if __name__ == "__main__":
    unittest.main()
