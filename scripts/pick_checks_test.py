"""The tests of pick-checks, on the real list of parts: python3 -I scripts/pick_checks_test.py"""

import importlib.machinery
import importlib.util
import pathlib
import sys
import unittest

sys.dont_write_bytecode = True
SCRIPT = str(pathlib.Path(__file__).resolve().parent/'pick-checks')
loader = importlib.machinery.SourceFileLoader('pick_checks', SCRIPT)
picker = importlib.util.module_from_spec(importlib.util.spec_from_loader('pick_checks', loader))
loader.exec_module(picker)
PARTS = picker.ship_parts.parts()


def targets(*changed):
    return list(picker.targets(changed, PARTS))


def checks(*changed):
    """The lines after the first one, which is always make local-check."""
    return [check for check, _ in picker.pick(changed, PARTS)][1:]


class PickChecksTest(unittest.TestCase):
    def test_a_change_of_the_site_or_the_server_builds_no_app(self):
        self.assertEqual(targets('vcdr-site/public/index.html'), ['test-scripts', 'test-site'])
        self.assertEqual(targets('vcdr-server/main.go'), ['test-scripts', 'test-server'])

    def test_an_app_gets_only_its_own_tests(self):
        self.assertEqual(targets('vcdr-ios/vcdr-keyboard/KeyboardView.swift'), ['test-scripts', 'test-ios'])
        self.assertEqual(targets('vcdr-mac/vcdrApp.swift', 'vendor/SherpaOnnx/Package.swift'), ['test-scripts', 'test-mac'])

    def test_shared_code_gets_the_tests_of_both_apps(self):
        for file in 'Shared/AI/LLMAdapter.swift', 'SharedTests/AI/StubURLProtocol.swift', 'vendor/TinyASR/Package.swift':
            self.assertEqual(targets(file), ['test-scripts', 'test-ios', 'test-mac'])

    def test_a_text_needs_no_part_and_nobody_to_look(self):
        files = 'README.md', 'vcdr-mac/docs/adr/0001.md', 'vcdr-ios/docs/app-store/screenshots/iphone/1.png', 'docs/verify.md'
        self.assertEqual((targets(*files), checks(*files)), (['test-scripts'], []))

    def test_an_eval_gets_the_tests_of_the_evals(self):
        for file in 'evals/dictation_prompts/score_run.py', 'evals/recordings/build_manifest.py':
            self.assertEqual(targets(file), ['test-scripts', 'test-evals'])

    def test_an_eval_with_no_tests_is_named_and_its_results_are_not(self):
        files = 'evals/dictionary_notes/score.py', 'evals/dictionary_notes/ledger-v2/run/outputs/1.txt'
        self.assertEqual((targets(*files), checks(*files)), (['test-scripts'], ['UNMAPPED ' + files[0]]))

    def test_a_prompt_on_the_server_names_the_apps_that_it_changes(self):
        file = 'vcdr-server/prompts.go'
        self.assertEqual(targets(file), ['test-scripts', 'test-server'])
        self.assertIn(('UNMAPPED ' + file, 'it also changes ios and mac, and the tests there do not see it'),
                      list(picker.pick([file], PARTS)))

    def test_a_file_that_no_check_sees_is_named(self):
        files = ['build-release.sh', 'vcdr-mac/vcdr-mac.entitlements', 'Makefile', 'mcp/server.py',
                 'vcdr-server/Dockerfile', 'vcdr-server/config/deploy.yml', 'vcdr-site/nginx.conf', 'vcdr-site/.kamal/secrets']
        self.assertEqual((targets(*files), checks(*files)), (['test-scripts'], ['UNMAPPED ' + file for file in files]))

    def test_a_change_of_stored_data_lands_alone_after_the_full_runs_of_its_parts(self):
        file = 'Shared/History/ConversationDatabaseSchema.swift'
        self.assertEqual(checks(file), ['LANDS-ALONE ' + file, 'make full-run PART=ios', 'make full-run PART=mac'])

    def test_each_file_that_the_script_names_is_there(self):
        files = picker.git('ls-files', '--cached', '--others', '--exclude-standard')
        for pattern in [*picker.TEXT, *picker.UNSEEN, *picker.ALONE, *sum(picker.OTHERS.values(), [])]:
            self.assertTrue(any(picker.matches(file, [pattern]) for file in files), pattern)


if __name__ == '__main__':
    unittest.main()
