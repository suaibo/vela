"""Budgets shared by local proposal generation and evidence validation."""
PROPOSAL_INPUT_BYTES = 2048


class IncompleteModelOutput(RuntimeError):
    """A completion was delivered but contains no usable structured result."""


class OutputTokenLimit(IncompleteModelOutput):
    """The provider generated only a prefix of the requested structured output."""
