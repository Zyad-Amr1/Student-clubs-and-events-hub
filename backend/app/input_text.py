"""Validate user-entered text before it reaches PostgreSQL."""

from unicodedata import category


def validate_text(value: str, field: str, *, multiline: bool = False) -> str:
    allowed_controls = "\t\r\n" if multiline else ""
    if any(
        character not in allowed_controls
        and (category(character) in {"Cc", "Cs"} or (
            not multiline and character in "\u2028\u2029"
        ))
        for character in value
    ):
        raise ValueError(f"{field} contains an unsupported character. Remove it and try again.")
    return value
