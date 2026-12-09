"""Budgets shared by local proposal generation and evidence validation."""
PROPOSAL_INPUT_BYTES = 2048


class OutputTokenLimit(RuntimeError):
    """The provider generated only a prefix of the requested structured output."""
