# Shared by the dev-agents hooks (sourced, not run): role lists and role-name normalization.
KNOWN_ROLES=" architect developer testing-engineer performance-engineer security-maintenance code-reviewer cicd-devops debugger critic sdd-orchestrator live-tester tech-writer researcher arch-analyst security-analyst "
READ_ONLY_ROLES=" critic code-reviewer arch-analyst security-analyst researcher live-tester "

normalize_role() {
  local r=${1#dev-agents:}
  [[ -n $r && $KNOWN_ROLES == *" $r "* ]] && echo "$r"
  return 0
}
