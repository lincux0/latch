enum AgentCli {
  opencode(id: 'opencode', label: 'OpenCode'),
  claudeCode(id: 'claude', label: 'Claude Code'),
  codex(id: 'codex', label: 'Codex'),
  antigravity(id: 'antigravity', label: 'Antigravity');

  const AgentCli({required this.id, required this.label});

  final String id;
  final String label;

  static AgentCli fromId(String? id) {
    for (final agent in values) {
      if (agent.id == id) {
        return agent;
      }
    }
    return AgentCli.opencode;
  }
}
