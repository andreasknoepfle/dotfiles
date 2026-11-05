# Editing files

- Change files with the Edit tool, and create them with the Write tool. Don't rewrite files with
  Python, sed, perl or other shell scripts, not even for multi-line replacements: Edit already
  requires an exact, unique match, so a script adds nothing but a diff that is harder to review.
- A script is fine only for a genuinely bulk or generated transformation, such as reformatting
  dozens of entries. Say so before running it.
- The Emacs MCP tools (imenu, xref, tree-sitter, project info) only read and navigate; they
  cannot edit. Use them to find usages and structure, for example xref references instead of grep
  when looking for every use of a symbol, and still make the change with Edit.
