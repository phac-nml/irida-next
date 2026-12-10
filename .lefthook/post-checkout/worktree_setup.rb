# frozen_string_literal: true

# Lefthook `post-checkout` script (see lefthook.yml and
# https://lefthook.dev/configuration/Scripts/). Lefthook runs scripts in
# this directory with Git's post-checkout arguments as ARGV, and with the
# working directory set to whichever working tree the checkout happened in
# (the new linked worktree itself, not necessarily the primary checkout):
# $1 = ref of previous HEAD, $2 = ref of new HEAD, $3 = "1" for a branch
# checkout or "0" for a file checkout. Since `core.hooksPath` is shared
# across worktrees, this applies to every worktree created off this repo,
# not just the primary checkout.
#
# `post-checkout` fires on every checkout (branch switches,
# `git checkout -- file`, clones, and `git worktree add`), so this only acts
# when both of the following hold, which together mean "this is a brand-new
# linked worktree":
#
#   1. The previous-HEAD argument is the all-zero SHA: the signal Git uses
#      for a brand-new checkout into an empty working tree, shared with
#      `git clone`'s initial checkout.
#   2. `.git` in the current directory is a *file* (a `gitdir:` pointer back
#      to the primary repo), not a directory. Only linked worktrees have
#      this; the primary checkout (including right after `git clone`) has a
#      real `.git` directory.
ZERO_SHA = "0" * 40
previous_head, = ARGV

exit 0 unless previous_head == ZERO_SHA
exit 0 unless File.file?(File.join(Dir.pwd, ".git"))

require_relative "../../bin/worktree_setup"

app_root = IO.popen(%w[git rev-parse --path-format=absolute --git-common-dir], &:read).strip
app_root = File.dirname(app_root) # strip the trailing "/.git"

WorktreeSetup.call(app_root: app_root, worktree_path: Dir.pwd)
