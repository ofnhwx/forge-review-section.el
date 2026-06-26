;;; forge-review-section.el --- Show pull-request reviews in forge buffers  -*- lexical-binding: t; -*-

;; Author: ofnhwx <ofnhwx@komunan.net>
;; Keywords: tools vc
;; Package-Requires: ((emacs "28.1") (forge "0.5"))

;;; Commentary:

;; Insert a Reviews section into forge pullreq buffers that lists each
;; review submission together with its inline review comments and reply
;; threads, fetched on demand via the `gh' CLI.  Fetched data is cached
;; buffer-locally; use `forge-review-section-refresh' to drop the cache
;; and re-fetch.

;;; Code:

(require 'cl-lib)
(require 'forge)
(require 'json)
(require 'magit-section)
(require 'subr-x)

(defgroup forge-review-section nil
  "Show pull-request reviews and inline comments in forge buffers."
  :group 'forge)

(defcustom forge-review-section-diff-hunk-context-lines 3
  "Number of context lines to show above the commented line(s) in a diff hunk.
The displayed snippet is the last N lines of `diff_hunk' where N equals
this many context lines plus the commented range size (1 for a single
line comment, or the range length for a multi-line comment)."
  :type 'integer
  :group 'forge-review-section)


(defvar-local forge-review-section--cache nil
  "Buffer-local cache for the current pullreq buffer.
Value is one of:
- nil: not fetched yet.
- `loading': a fetch is in flight.
- \\(REVIEWS . COMMENTS\\): fetched payload, each a list of alists.")

;;;###autoload
(define-minor-mode forge-review-section-mode
  "Insert a Reviews section in forge pullreq buffers."
  :global t
  :group 'forge-review-section
  (if forge-review-section-mode
      (advice-add 'forge-topic-refresh-buffer :after
                  #'forge-review-section--insert)
    (advice-remove 'forge-topic-refresh-buffer
                   #'forge-review-section--insert)))

(defun forge-review-section--insert ()
  "Insert the Reviews section into the current forge pullreq buffer."
  (when (derived-mode-p 'forge-pullreq-mode)
    (pcase forge-review-section--cache
      ('nil
       (forge-review-section--render-placeholder "Loading reviews...")
       (forge-review-section--fetch))
      ('loading
       (forge-review-section--render-placeholder "Loading reviews..."))
      (`(,reviews . ,comments)
       (forge-review-section--render reviews comments)))))

(defun forge-review-section--render-placeholder (msg)
  "Insert a placeholder Reviews section displaying MSG."
  (let ((inhibit-read-only t)
        ;; By the time our :after advice runs, the (topicbuf) section
        ;; opened by `forge-topic-refresh-buffer' has already closed,
        ;; so both `magit-insert-section--current' and
        ;; `magit-insert-section--parent' are nil.  When the parent is
        ;; nil, `magit-insert-section' replaces `magit-root-section'
        ;; with our section, after which `magit-section-toggle' errors
        ;; with "Cannot hide root section".  Rebinding both to the
        ;; existing root keeps our section attached as a child.
        (magit-insert-section--current magit-root-section)
        (magit-insert-section--parent magit-root-section))
    (save-excursion
      (goto-char (point-max))
      (magit-insert-section (forge-review-section)
        (magit-insert-heading "Reviews")
        (insert (propertize msg 'font-lock-face 'magit-dimmed) "\n\n")))))

(defun forge-review-section--fetch ()
  "Kick off async fetches for the current pullreq's reviews and comments."
  (let* ((topic forge-buffer-topic)
         (repo (forge-get-repository topic))
         (owner (oref repo owner))
         (name (oref repo name))
         (number (oref topic number))
         (buf (current-buffer))
         (state (list nil nil))
         (completed 0))
    (setq forge-review-section--cache 'loading)
    (cl-labels ((done (slot data)
                  (when (buffer-live-p buf)
                    (with-current-buffer buf
                      (setf (nth slot state) data)
                      (cl-incf completed)
                      (when (= completed 2)
                        (setq forge-review-section--cache
                              (cons (nth 0 state) (nth 1 state)))
                        (let ((wps (mapcar (lambda (w) (cons w (window-point w)))
                                           (get-buffer-window-list buf nil t))))
                          (magit-refresh)
                          (dolist (wp wps)
                            (when (window-live-p (car wp))
                              (set-window-point
                               (car wp)
                               (min (cdr wp)
                                    (with-current-buffer (window-buffer (car wp))
                                      (point-max))))))))))))
      (forge-review-section--gh-async
       (format "/repos/%s/%s/pulls/%d/reviews" owner name number)
       (lambda (data) (done 0 data)))
      (forge-review-section--gh-async
       (format "/repos/%s/%s/pulls/%d/comments" owner name number)
       (lambda (data) (done 1 data))))))


(defun forge-review-section--gh-async (endpoint callback)
  "Run `gh api ENDPOINT' asynchronously and call CALLBACK with parsed JSON.
CALLBACK receives nil when the process exits non-zero or the output cannot
be parsed."
  (let ((stdout (generate-new-buffer " *forge-review-section gh*")))
    (make-process
     :name (format "forge-review-section %s" endpoint)
     :buffer stdout
     :command (list "gh" "api" "--paginate" endpoint)
     ;; Force a pipe instead of a pty so that `gh' detects a
     ;; non-terminal stdout and skips ANSI color escapes, which would
     ;; otherwise contaminate the JSON output.
     :connection-type 'pipe
     :noquery t
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (unwind-protect
             (let ((status (process-exit-status proc))
                   (data nil))
               (cond
                ((not (zerop status))
                 (message "forge-review-section: gh exited %d for %s: %s"
                          status endpoint
                          (with-current-buffer stdout
                            (buffer-substring-no-properties
                             (point-min)
                             (min (point-max) (+ (point-min) 400))))))
                (t
                 (let ((content (with-current-buffer stdout
                                  (buffer-substring-no-properties
                                   (point-min) (point-max)))))
                   (condition-case err
                       (setq data (json-parse-string
                                   content
                                   :array-type 'list
                                   :object-type 'alist
                                   :null-object nil))
                     (error
                      (let* ((bytes (encode-coding-string
                                     (substring content 0 (min 32 (length content)))
                                     'utf-8))
                             (hex (mapconcat (lambda (c) (format "%02x" c))
                                             bytes " ")))
                        (message "forge-review-section: parse error for %s: %s | %d chars | first bytes: %s"
                                 endpoint (error-message-string err)
                                 (length content) hex)))))))
               (funcall callback data))
           (kill-buffer stdout)))))))

(defun forge-review-section--render (reviews comments)
  "Insert the Reviews section using REVIEWS and inline COMMENTS."
  (let ((inhibit-read-only t)
        ;; See `forge-review-section--render-placeholder' for why we
        ;; rebind `magit-insert-section--current' to the buffer root.
        (magit-insert-section--current magit-root-section)
        (magit-insert-section--parent magit-root-section))
    (save-excursion
      (goto-char (point-max))
      (magit-insert-section (forge-review-section)
        (magit-insert-heading "Reviews")
        (if (null reviews)
            (insert (propertize "No reviews." 'font-lock-face 'magit-dimmed) "\n\n")
          (dolist (review (forge-review-section--sort-by-time reviews))
            (forge-review-section--render-review review comments)))))))

(defun forge-review-section--sort-by-time (reviews)
  "Return REVIEWS sorted by `submitted_at' ascending (oldest first)."
  (sort (copy-sequence reviews)
        (lambda (a b)
          (string< (or (alist-get 'submitted_at a) "")
                   (or (alist-get 'submitted_at b) "")))))

(defun forge-review-section--state-face (state)
  "Return a face appropriate for review STATE."
  (pcase state
    ("APPROVED"          'magit-bisect-good)
    ("CHANGES_REQUESTED" 'magit-bisect-bad)
    ("DISMISSED"         'magit-dimmed)
    (_                   'magit-section-secondary-heading)))

(defun forge-review-section--clean-body (body)
  "Strip noisy HTML markup commonly added by review bots from BODY."
  (when body
    (let ((s body))
      (setq s (replace-regexp-in-string "<!--[^>]*?-->" "" s))
      (setq s (replace-regexp-in-string "</?sub>" "" s))
      (setq s (replace-regexp-in-string "<br[ /]*>" "\n" s))
      (string-trim s))))

(defun forge-review-section--fontify-hunk-line (line)
  "Return LINE propertized as a diff line."
  (cond
   ((string-prefix-p "+" line) (propertize line 'font-lock-face 'diff-added))
   ((string-prefix-p "-" line) (propertize line 'font-lock-face 'diff-removed))
   ((string-prefix-p "@@" line) (propertize line 'font-lock-face 'diff-hunk-header))
   (t line)))

(defun forge-review-section--render-review (review all-comments)
  "Insert REVIEW and the entries of ALL-COMMENTS that belong to it."
  (let* ((id    (alist-get 'id review))
         (user  (let-alist review .user.login))
         (state (alist-get 'state review))
         (date  (when-let ((d (alist-get 'submitted_at review)))
                  (format-time-string "%Y-%m-%d %H:%M:%S %Z"
                                      (date-to-time d) "Asia/Tokyo")))
         (body  (alist-get 'body review))
         (mine  (cl-remove-if-not
                 (lambda (c) (eql (alist-get 'pull_request_review_id c) id))
                 all-comments))
         (tops  (cl-remove-if (lambda (c) (alist-get 'in_reply_to_id c)) mine))
         ;; A review whose only inline activity is a reply gets emptied
         ;; from this section -- the reply is rendered under whichever
         ;; review owns the thread's root, not here.
         (empty (and (or (not body) (string-empty-p body))
                     (null tops)))
         (head-rev (and forge-buffer-topic (oref forge-buffer-topic head-rev)))
         (review-rev (alist-get 'commit_id review))
         ;; The REST API has no equivalent of GraphQL's `isOutdated', so
         ;; we approximate it: a review is treated as outdated when its
         ;; commit_id no longer matches the current HEAD AND none of its
         ;; inline comments still resolve to a position in the current
         ;; diff (i.e. `position' is non-nil for at least one).  For a
         ;; review that has only a body and no inline comments, the
         ;; commit_id mismatch alone decides the verdict.
         ;;
         ;; We do NOT use commit_id mismatch alone, because that would
         ;; flag any review submitted before a later force-push or
         ;; subsequent commit -- including ones whose inline threads are
         ;; still anchored in the current diff and which GitHub's web UI
         ;; clearly shows as live.
         (any-live-comment
          (cl-some (lambda (c) (alist-get 'position c)) mine))
         (outdated (and head-rev review-rev
                        (not (equal head-rev review-rev))
                        (not any-live-comment))))
    (unless empty
    (magit-insert-section (forge-review review t)
      (magit-insert-heading
        (format "%s  %s  %s%s"
                (propertize (or user "(ghost)") 'font-lock-face 'forge-post-author)
                (propertize (or state "")
                            'font-lock-face (forge-review-section--state-face state))
                (propertize (or date "")        'font-lock-face 'forge-post-date)
                (if outdated
                    (propertize "  (outdated)" 'font-lock-face 'magit-dimmed)
                  "")))
      (when (and body (not (string-empty-p body)))
        (insert (forge--fontify-markdown body) "\n"))
      ;; Pass ALL-COMMENTS (not MINE) when walking the reply tree: a
      ;; reply to one of this review's comments is itself part of a
      ;; different review object, so MINE alone would miss the replies.
      (dolist (c (forge-review-section--sort-by-loc tops))
        (forge-review-section--render-thread c all-comments 0))
      (insert "\n")))))

(defun forge-review-section--sort-by-loc (comments)
  "Return COMMENTS sorted by `path' then `line' ascending."
  (sort (copy-sequence comments)
        (lambda (a b)
          (let ((pa (or (alist-get 'path a) ""))
                (pb (or (alist-get 'path b) "")))
            (if (string= pa pb)
                (< (or (alist-get 'line a) 0)
                   (or (alist-get 'line b) 0))
              (string< pa pb))))))

(defun forge-review-section--render-thread (root all depth)
  "Insert ROOT comment at DEPTH and recurse into its replies from ALL."
  (forge-review-section--render-comment root depth)
  (dolist (reply (cl-remove-if-not
                  (lambda (c) (eql (alist-get 'in_reply_to_id c)
                                   (alist-get 'id root)))
                  all))
    (forge-review-section--render-thread reply all (1+ depth))))

(defun forge-review-section--render-comment (comment depth)
  "Insert a single COMMENT (with its diff hunk) indented by DEPTH."
  (let* ((user   (let-alist comment .user.login))
         (path   (alist-get 'path comment))
         (line   (alist-get 'line comment))
         (body   (alist-get 'body comment))
         (reply  (alist-get 'in_reply_to_id comment))
         ;; Replies inherit their root's diff hunk and would duplicate
         ;; the surrounding code if shown, so suppress the hunk for
         ;; them and rely on the root comment to display it once.
         (diff   (and (not reply) (alist-get 'diff_hunk comment)))
         ;; `line' becomes nil once the commented line no longer exists
         ;; in the current diff, matching what GitHub's web UI calls an
         ;; outdated comment.  We do NOT also gate this on `position',
         ;; because `position' can be null on otherwise live comments
         ;; depending on how the API resolves multi-hunk files.
         (outdated (null line))
         (indent (make-string (+ 2 (* 2 depth)) ?\s))
         (outdated-tag (if outdated
                           (propertize "  (outdated)" 'font-lock-face 'magit-dimmed)
                         "")))
    (magit-insert-section (forge-review-comment comment)
      (magit-insert-heading
        ;; Replies share the file/line with their root comment, so
        ;; repeating the path:line on every reply is just noise -- only
        ;; the author (and outdated tag, if any) are shown for replies.
        (if reply
            (format "%s%s%s"
                    indent
                    (propertize (or user "(ghost)") 'font-lock-face 'forge-post-author)
                    outdated-tag)
          (format "%s%s:%s  %s%s"
                  indent
                  (propertize (or path "?") 'font-lock-face 'magit-filename)
                  (propertize (if line (number-to-string line) "?")
                              'font-lock-face 'magit-section-secondary-heading)
                  (propertize (or user "(ghost)") 'font-lock-face 'forge-post-author)
                  outdated-tag)))
      (when (and diff (not (string-empty-p diff)))
        (let* ((all (split-string diff "\n"))
               (start-line (alist-get 'start_line comment))
               (end-line (alist-get 'line comment))
               (range-size (if (and start-line end-line)
                               (max 1 (1+ (- end-line start-line)))
                             1))
               (keep (+ range-size forge-review-section-diff-hunk-context-lines))
               (omitted (max 0 (- (length all) keep)))
               (tail (if (> omitted 0) (nthcdr omitted all) all))
               ;; When we elide leading hunk lines, prepend the
               ;; original `@@' header so the reader still sees the
               ;; file location and section that the snippet belongs to.
               (header (and (> omitted 0)
                            (car all)
                            (string-prefix-p "@@" (car all))
                            (car all)))
               (bar (propertize "│ " 'font-lock-face 'magit-dimmed)))
          (when header
            (insert indent "  " bar
                    (forge-review-section--fontify-hunk-line header)
                    "\n"))
          (dolist (l tail)
            (insert indent "  " bar
                    (forge-review-section--fontify-hunk-line l)
                    "\n"))))
      (let ((clean (forge-review-section--clean-body body)))
        (when (and clean (not (string-empty-p clean)))
          (when (and diff (not (string-empty-p diff)))
            (insert "\n"))
          (dolist (l (split-string (forge--fontify-markdown clean) "\n"))
            (insert indent "  " l "\n"))))
      (insert "\n"))))

;;;###autoload
(defun forge-review-section-refresh ()
  "Drop the buffer-local cache and refresh the current forge buffer."
  (interactive)
  (setq forge-review-section--cache nil)
  (magit-refresh))

(provide 'forge-review-section)
;;; forge-review-section.el ends here
