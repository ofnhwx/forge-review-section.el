# forge-review-section

Emacs package that inserts a Reviews section into forge pull-request buffers, listing each review submission along with its inline review comments and reply threads, fetched via the `gh` CLI.

## Features

- **Reviews section**: Adds a `Reviews` section to the forge pullreq buffer, listing each review in chronological order
- **Review state coloring**: APPROVED / CHANGES_REQUESTED / DISMISSED / COMMENTED are color-coded
- **Inline comments**: Each review's inline comments are shown grouped by file/line, with the surrounding diff hunk snippet
- **Reply threads**: Replies that span across review boundaries are rendered as an indented tree under the root comment
- **Outdated marker**: Reviews whose `commit_id` no longer matches the PR HEAD and which have no live inline comments are flagged `(outdated)`
- **JST timestamps**: Submission times are displayed in Asia/Tokyo
- **Buffer-local cache**: Fetched data is cached per buffer; use `M-x forge-review-section-refresh` to drop the cache and re-fetch

## Requirements

- Emacs 28.1 or later
- [forge](https://github.com/magit/forge)
- [gh](https://cli.github.com/) CLI

## Installation

### Manual Installation

1. Clone this repository or download `forge-review-section.el`
2. Add to your Emacs configuration:

```elisp
(add-to-list 'load-path "/path/to/forge-review-section")
(require 'forge-review-section)
(forge-review-section-mode 1)
```

### Using straight.el

```elisp
(straight-use-package
 '(forge-review-section :type git :host github :repo "ofnhwx/forge-review-section"))
(forge-review-section-mode 1)
```

## Usage

### Enable

```elisp
(forge-review-section-mode 1)
```

Once enabled, opening any forge pullreq buffer triggers an async fetch of `/pulls/:n/reviews` and `/pulls/:n/comments` and inserts a `Reviews` section at the end of the buffer.

### Manual commands

```elisp
;; Toggle the global mode (adds/removes the advice)
M-x forge-review-section-mode

;; Drop the buffer-local cache and re-fetch
M-x forge-review-section-refresh
```

## Configuration

### Context lines around the commented range

```elisp
(setq forge-review-section-diff-hunk-context-lines 3)
```

The displayed diff snippet shows the last `range-size + N` lines of `diff_hunk`, where `range-size` is 1 for a single-line comment or the range length for a multi-line comment. When the hunk is truncated, the original `@@` header is prepended so the file location is still visible.

## License

GPL-3.0-or-later

## Author

ofnhwx
