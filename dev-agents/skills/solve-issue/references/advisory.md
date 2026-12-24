# Solving a Draft Security Advisory

Read when the argument is a `GHSA-` id. The advisory is unpublished: until the maintainer publishes it, nothing about it may appear on a public surface. These steps replace steps 1–5 of [solve-issue](../SKILL.md).

## Confidentiality

Binding for the lead and every spawned agent; pass it on in every spawn prompt:

- Never push the branch to `origin`, and never open a PR, issue, comment, or discussion about the vulnerability in the public repository. This covers `Closes` lines, relations, and follow-up issues: a security-related follow-up goes to the user
- Branch name, commit messages, changelog, code comments, and test names describe the change neutrally, without the GHSA id, the word "vulnerability", or an exploit: they become public at merge, before or together with the advisory
- Keep the details in the advisory, the private fork, and `.local/` (gitignored); never put them in web searches or other external services

## Steps

**1. Fetch.** `gh api 'repos/{owner}/{repo}/security-advisories/<GHSA-id>'`. Continue only when `state` is `draft`; for `triage` (a private report the maintainer has not accepted yet), `published`, or `closed`, stop and report. If `private_fork` is set, list its PRs with `gh pr list --repo <private_fork.full_name>`: an open one means the fix is already in progress, so stop and report it.

**2. Private fork.** Reuse `private_fork`. When it is null, tell the user the fork will be created, then:

```bash
gh api -X POST 'repos/{owner}/{repo}/security-advisories/<GHSA-id>/forks' --jq '{full_name, private, clone_url, ssh_url, default_branch}'
```

Creation is asynchronous and can take up to 5 minutes: wait until `gh repo view <fork>` succeeds. Check that `private` is `true` before any push. If the fork cannot be created (no admin or security manager role, or a repository that does not support it), stop and ask the user; never fall back to a public branch.

**3. Worktree.** Sync the default branch as in solve-issue step 3, then `EnterWorktree` with a neutral branch name: `fix/<what the change does>`, not derived from the advisory summary when that names the flaw.

**4. Develop.**

```
Skill(skill: "dev-agents:team-develop", args: "Security fix for an unpublished advisory; use the security chain.\n\nSummary: {summary}\nSeverity: {severity}, CWE: {cwe_ids}\nAffected: {vulnerabilities}\n\n{description}\n\nWorking branch: {branch-name}\n\nConfidentiality (pass to every agent): {the rules above}\n\nStep 9 override: do not push to origin and do not open a PR in the public repository. Push and open the PR only in the private fork {fork}, with the commands below. Follow-up issues related to this vulnerability are reported to the user, not filed.\n\n{the commands of step 5}")
```

**5. Push and PR.** Address the fork explicitly, without adding a remote, so no later command can resolve to the public repository. Use the URL form (`clone_url` or `ssh_url`) that `origin` uses:

```bash
git push <fork-url> HEAD:refs/heads/<branch>
gh pr create --repo <fork> --base <default_branch> --head <branch> --title "..." --body "..."
```

If `gh pr create` is refused, give the user the advisory's `html_url`, where **Compare & pull request** opens the same PR.

**6. Hand over.** CI does not run in a temporary private fork, so the local full check suite is the only gate: it must have passed on the final diff. Report the PR and the advisory `html_url`. Merging the fork's PR, setting the patched versions, requesting a CVE, and publishing the advisory are the maintainer's decisions on the advisory page; never change the advisory's state yourself.
