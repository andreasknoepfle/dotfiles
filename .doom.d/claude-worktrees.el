;;; $DOOMDIR/claude-worktrees.el -*- lexical-binding: t; -*-

;; Move Claude work between git worktrees.  Each command opens the worktree in its own
;; Doom workspace (the one SPC p p / SPC p w would give it) and starts a new Claude
;; session there, so it shows up in the sessions sidebar like any other.
;;
;; SPC l W   resume a conversation of this project in another worktree
;; SPC l n   spin off a task: new worktree on a new branch, Claude starts with a prompt

(require 'seq)
(require 'subr-x)

(defcustom my/claude-worktree-directory-function #'my/claude-worktree-sibling-directory
  "Function returning the directory for a new worktree.
Called with the main checkout's root and the new branch name."
  :type 'function
  :group 'claude-code-ide)

(defun my/claude-worktree-sibling-directory (main-root branch)
  "Return MAIN-ROOT_BRANCH next to MAIN-ROOT, e.g. ~/repos/app_TC-123-fix."
  (file-name-as-directory
   (concat (directory-file-name main-root) "_"
           (replace-regexp-in-string "[^[:alnum:]._-]+" "-" branch))))

;;; Starting a session in another worktree

(defun my/claude--start-in (dir &optional flags)
  "Open project DIR in its workspace and start a new Claude session there.
FLAGS is a string of extra CLI arguments, already shell-quoted."
  (require 'claude-code-ide)
  (require 'projectile)
  (let ((+workspaces-switch-project-function
         ;; Doom calls this once the workspace exists, instead of prompting for a file.
         (lambda (root)
           (let ((default-directory root)
                 (claude-code-ide-cli-extra-flags
                  (string-join (delq nil (list (unless (string-empty-p claude-code-ide-cli-extra-flags)
                                                 claude-code-ide-cli-extra-flags)
                                               flags))
                               " ")))
             (claude-code-ide))))
        (current-prefix-arg nil))  ; a prefix arg makes Doom skip the function above
    (projectile-switch-project-by-name dir)))

;;; Resume a conversation in another worktree

(defun my/claude--transcript-dir (dir)
  "Return the directory where Claude Code stores the conversations run in DIR."
  (expand-file-name (replace-regexp-in-string "[^a-zA-Z0-9]" "-"
                                              (directory-file-name (file-truename dir)))
                    (expand-file-name "projects" (or (getenv "CLAUDE_CONFIG_DIR") "~/.claude"))))

(defun my/claude--transcript-summary (file)
  "Return the first real user prompt in the transcript FILE on one line, or nil."
  (with-temp-buffer
    (insert-file-contents file nil 0 200000)
    (goto-char (point-min))
    (catch 'found
      (while (not (eobp))
        (when-let* ((entry (ignore-errors
                             (json-parse-string
                              (buffer-substring (line-beginning-position) (line-end-position))
                              :object-type 'alist :null-object nil :false-object nil)))
                    ((equal (alist-get 'type entry) "user"))
                    (content (alist-get 'content (alist-get 'message entry)))
                    (text (if (stringp content)
                              content
                            (and (vectorp content)
                                 (seq-some (lambda (part) (and (listp part) (alist-get 'text part)))
                                           content))))
                    ((not (string-prefix-p "<" text))))  ; command wrappers, caveats
          (throw 'found (truncate-string-to-width
                         (string-trim (replace-regexp-in-string "[ \t\n]+" " " text))
                         80 nil nil "…")))
        (forward-line 1)))))

(defun my/claude--pick-transcript (dir)
  "Ask which conversation recorded for DIR to use, newest first.  Return its file."
  (let* ((tdir (my/claude--transcript-dir dir))
         (files (and (file-directory-p tdir)
                     (sort (directory-files tdir t "\\.jsonl\\'") #'file-newer-than-file-p)))
         (candidates
          (mapcar (lambda (file)
                    (cons (format "%s  %s  %s"
                                  (format-time-string "%m-%d %H:%M"
                                                      (file-attribute-modification-time
                                                       (file-attributes file)))
                                  (substring (file-name-base file) 0 8)
                                  (or (my/claude--transcript-summary file) "(no prompt)"))
                          file))
                  files)))
    (cond ((null candidates) (user-error "No Claude conversations recorded for %s" dir))
          ((null (cdr candidates)) (cdar candidates))
          (t (cdr (assoc (completing-read
                          "Conversation: "
                          (lambda (string predicate action)
                            (if (eq action 'metadata)
                                '(metadata (display-sort-function . identity))
                              (complete-with-action action candidates string predicate)))
                          nil t)
                         candidates))))))

(defun my/claude--other-worktrees (dir)
  "Return ((DISPLAY . PATH) ...) for the checkouts of DIR's repository except DIR."
  (require 'projectile)
  (mapcar (lambda (worktree)
            (let ((path (plist-get worktree :path)))
              (cons (format "%s  %s"
                            (or (plist-get worktree :label) "")
                            (abbreviate-file-name path))
                    path)))
          (seq-remove (lambda (worktree)
                        (or (plist-get worktree :prunable)
                            (file-equal-p (plist-get worktree :path) dir)))
                      (projectile-project-worktrees dir))))

;;;###autoload
(defun my/claude-resume-in-worktree ()
  "Resume a Claude conversation of this project in another git worktree.
Claude Code only finds conversations recorded for the directory it runs in, so
the transcript is copied over to the target worktree first (the original stays
where it is).  A new session then resumes it in the worktree's workspace."
  (interactive)
  (require 'claude-code-ide)
  (let* ((from (claude-code-ide--get-working-directory))
         (targets (or (my/claude--other-worktrees from)
                      (user-error "No other worktree of %s" from)))
         (to (cdr (assoc (completing-read "Resume in worktree: " targets nil t) targets)))
         (file (my/claude--pick-transcript from))
         (copy (expand-file-name (file-name-nondirectory file) (my/claude--transcript-dir to))))
    (when (or (not (file-exists-p copy)) (file-newer-than-file-p file copy))
      (make-directory (file-name-directory copy) t)
      (copy-file file copy t))
    (my/claude--start-in to (concat "--resume " (file-name-base file)))))

;;; Spin off a task into a new worktree

;;;###autoload
(defun my/claude-spin-off-task (branch prompt)
  "Create a worktree on the new BRANCH and start Claude there with PROMPT.
The branch starts at the current HEAD.  An empty PROMPT starts Claude without one."
  (interactive (list (read-string "New branch: ")
                     (read-string "Prompt for Claude (empty for none): ")))
  (require 'claude-code-ide)
  (when (string-empty-p (string-trim branch))
    (user-error "Branch name required"))
  (let* ((from (claude-code-ide--get-working-directory))
         (main (or (car (my/claude-sidebar--git-info from))
                   (user-error "Not in a git repository")))
         (dir (funcall my/claude-worktree-directory-function main (string-trim branch)))
         (default-directory from))
    (with-temp-buffer
      (unless (zerop (call-process "git" nil t nil "worktree" "add" "-b" (string-trim branch) dir))
        (user-error "git worktree add failed: %s" (string-trim (buffer-string)))))
    (clrhash my/claude-sidebar--git-cache)
    (my/claude--start-in dir (unless (string-empty-p (string-trim prompt))
                               (shell-quote-argument prompt)))))

(map! :leader
      :desc "Resume in other worktree" "l W" #'my/claude-resume-in-worktree
      :desc "Spin off task to worktree" "l n" #'my/claude-spin-off-task)
