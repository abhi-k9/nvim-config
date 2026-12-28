# From the repository root, use make check for Lua and make check-docs
# for the guides and plugin and Node inventories. Plain make also runs the editor
# tests, which can download missing plugins into an isolated test cache.
# See docs/development/testing.md for single-spec and Windows commands.
#
# make format rewrites files. Protect intentionally aligned columns with
# -- stylua: ignore start and -- stylua: ignore end. Inside a table StyLua
# can still adjust spaces before trailing comments.

NVIM      ?= nvim
LUACHECK  ?= luacheck
STYLUA    ?= stylua
PYTHON    ?= python3

.PHONY: test test-scoper test-seed lint format fmt-check check check-docs check-actions check-performance check-inventory check-dependencies all ci hooks

all: check check-docs test

# Local CI includes all three suites. Platform-specific checks, such as
# the Windows debugger fixture, also need their native runners.
ci: check check-docs check-actions check-performance check-dependencies test test-scoper test-seed

# Both gates validate the shipped inventories. Make builds it once per run.
check-inventory:
	$(PYTHON) scripts/audit-dependencies.py offline --check-docs
	$(PYTHON) scripts/audit-node-requirements.py offline --check-docs --actionable

check-dependencies: check-inventory
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) -m unittest discover -s tests -p "dependency_audit_test.py"
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) -m unittest discover -s tests -p "node_requirements_test.py"

# Offline fixture, lifecycle and report checks. Real timings are opt-in.
check-performance:
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) -m unittest discover -s tests -p "*performance_test.py"

check-actions:
	$(PYTHON) scripts/update-ci-actions.py --check
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) -m unittest discover -s tests -p "ci_actions_test.py"

# Enable the tracked pre-commit hook for this clone. Undo with
# git config --unset core.hooksPath if there was no previous override.
hooks:
	git config core.hooksPath .githooks
	@echo "pre-commit hook enabled (core.hooksPath = .githooks)"

test:
	$(PYTHON) tests/bootstrap_git_test.py
	$(PYTHON) tests/profile_launcher_test.py
	$(NVIM) --headless --noplugin -u NONE -i NONE -l tests/run.lua

test-scoper:
	$(NVIM) --headless --noplugin -u NONE -i NONE -l tests/run_scoper.lua

# scripts/offline-seed.py against hostile seeds and a fake nvim; no network.
test-seed:
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) -m unittest discover -s tests -p "offline_seed_test.py"

lint:
	$(LUACHECK) init.lua lua/ scripts/ tests/

format:
	$(STYLUA) init.lua lua/ scripts/ tests/

fmt-check:
	$(STYLUA) --check init.lua lua/ scripts/ tests/

# The shell script compares source and guide content. The Python tests
# also check links and the generated shortcut index, then exercise failure
# cases in temporary copies. Neither step starts Neovim.
check-docs: check-inventory
	sh scripts/check-docs.sh
	PYTHONDONTWRITEBYTECODE=1 $(PYTHON) -m unittest discover -s tests -p "docs_guard_test.py"

check: lint fmt-check
