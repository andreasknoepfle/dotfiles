;;; $DOOMDIR/claude-sessions.el -*- lexical-binding: t; -*-

;; Claude Code session status and a left sidebar listing every Doom project workspace and
;; claude-code-ide session, grouped by repository, with git worktrees marked by a branch
;; icon.  A workspace whose project has no session shows a grey "no session" icon.
;;
;; SPC o l   toggle the sidebar
;;
;; In the sidebar:
;;   RET / click   show the session in the Claude side window
;;   o     show the session in the main window
;;         (both switch to the row's workspace first; without a session they only switch)
;;   c     start a new session in the project (or worktree) at point
;;   D     stop the session at point
;;   n/p   next/previous row
;;   gr    refresh (also re-reads branches)
;;   q     close

;;; Status

;; Claude Code reports its state via OSC 7501 (and OSC 9;4), which ghostel keeps per
;; terminal in `ghostel-program-status' and shows in the mode line.  These styles are
;; used by the sidebar and, in Claude buffers, by ghostel's mode-line label.
(defconst my-claude-status-styles
  '((working  "🤖" "Thinking"     (:foreground "orange" :weight bold))
    (blocked  "🚨" "Needs Review" (:foreground "red" :weight bold))
    (question "❓" "Question"     (:foreground "red" :weight bold))
    (error    "❌" "Error"        error)
    (done     "🟢" "Done"         (:foreground "green"))
    (idle     "⚪" "Idle"         shadow))
  "Per state (or `blocked' kind): (ICON LABEL FACE).")

(defun my-claude-status (buffer)
  "Return the Claude Code status of BUFFER: an entry of `my-claude-status-styles'.
Uses the most urgent ghostel program status record; no record means idle."
  (let* ((ghostel (featurep 'ghostel-status))
         (records (and ghostel (buffer-local-value 'ghostel-program-status buffer)))
         (state (or (and ghostel
                         (ghostel-status-buffer-state buffer '(blocked error done working idle)))
                    'idle))
         (kind (plist-get (cdr (cl-find state records
                                        :key (lambda (entry) (plist-get (cdr entry) :state))))
                          :kind)))
    (or (and (eq state 'blocked) (assq kind my-claude-status-styles))
        (assq state my-claude-status-styles))))

(defun my-claude-status-mode-line-labels-h (&rest _)
  "In Claude buffers, label ghostel's mode-line status like \"🤖 Claude: Thinking\"."
  (when (and (bound-and-true-p claude-code-ide--session)
             (not (local-variable-p 'ghostel-status-mode-line-labels)))
    (setq-local ghostel-status-mode-line-labels
                (mapcar (pcase-lambda (`(,key ,icon ,label ,_face))
                          (cons key (format "%s Claude: %s" icon label)))
                        my-claude-status-styles))))

(after! ghostel
  ;; Doom hides the mode line in ghostel buffers, which would hide the status.
  (remove-hook 'ghostel-mode-hook #'mode-line-invisible-mode)
  ;; Before `ghostel-status-mode-line' renders the label.
  (add-hook 'ghostel-program-status-functions #'my-claude-status-mode-line-labels-h -50)
  (add-hook 'ghostel-program-status-functions #'my/claude-sidebar-schedule-refresh))

;;; Sidebar

(defvar my/claude-sidebar-buffer-name "*claude-sessions*")
(defvar my/claude-sidebar-width 38)

(defface my/claude-sidebar-project '((t :inherit font-lock-keyword-face :weight bold))
  "Repository headers in the Claude sidebar."
  :group 'claude-code-ide)

(defface my/claude-sidebar-worktree '((t :inherit font-lock-constant-face))
  "Worktree icon in the Claude sidebar."
  :group 'claude-code-ide)

(defvar my/claude-sidebar--git-cache (make-hash-table :test 'equal)
  "Project directory -> (MAIN-ROOT WORKTREE-P BRANCH).")

(defun my/claude-sidebar--git-info (dir)
  "Return (MAIN-ROOT WORKTREE-P BRANCH) for the project in DIR, cached.
MAIN-ROOT is the main checkout (the parent of the shared git dir), so all
worktrees of a repository share it.  Outside git, MAIN-ROOT is DIR itself."
  (with-memoization (gethash dir my/claude-sidebar--git-cache)
    (let* ((default-directory dir)
           (lines (ignore-errors
                    (process-lines "git" "rev-parse" "--path-format=absolute"
                                   "--show-toplevel" "--git-common-dir"
                                   "--abbrev-ref" "HEAD"))))
      (if (= (length lines) 3)
          (let ((top (file-name-as-directory (nth 0 lines)))
                (main (file-name-directory (directory-file-name (nth 1 lines)))))
            (list main
                  (not (equal top main))
                  (unless (equal (nth 2 lines) "HEAD") (nth 2 lines))))
        (list (file-name-as-directory (expand-file-name dir)) nil nil)))))

(defun my/claude-sidebar--normalize-dir (dir)
  "Return DIR as a canonical directory name, for comparing project roots."
  (file-name-as-directory (file-truename dir)))

(defun my/claude-sidebar--workspace-dirs ()
  "Return the project root of every Doom workspace that has one."
  (when (bound-and-true-p persp-mode)
    (delq nil (mapcar (lambda (workspace)
                        (persp-parameter '+workspace-project workspace))
                      (+workspace-list)))))

(defun my/claude-sidebar--groups ()
  "Return sessions and workspaces as ((MAIN-ROOT . ROWS) ...), sorted by repository name.
Each row is (SESSION WORKTREE-P LABEL DIR).  SESSION is nil for a workspace whose
project has no session.  The main checkout sorts first."
  (let (groups seen)
    (cl-flet ((add (dir session instance)
                (pcase-let* ((`(,main ,worktree ,branch) (my/claude-sidebar--git-info dir))
                             (label (concat (or branch (file-name-nondirectory
                                                        (directory-file-name dir)))
                                            (and instance (concat ":" instance))))
                             (group (or (assoc main groups)
                                        (car (push (list main) groups)))))
                  (push (list session worktree label dir) (cdr group)))))
      (dolist (session (claude-code-ide-mcp--active-sessions))
        (let ((buffer (claude-code-ide-mcp-session-buffer session))
              (dir (claude-code-ide-mcp-session-project-dir session)))
          (when (and (buffer-live-p buffer)
                     (not (claude-code-ide-mcp-session-cleanup-done session)))
            (push (my/claude-sidebar--normalize-dir dir) seen)
            (add dir session (claude-code-ide-mcp-session-instance-name session)))))
      (dolist (dir (my/claude-sidebar--workspace-dirs))
        (let ((normalized (my/claude-sidebar--normalize-dir dir)))
          (unless (member normalized seen)
            (push normalized seen)
            (add dir nil nil)))))
    (cl-flet ((name (dir) (file-name-nondirectory (directory-file-name dir))))
      (mapcar (lambda (group)
                (cons (car group)
                      (sort (cdr group)
                            (lambda (a b)
                              (if (eq (nth 1 a) (nth 1 b))
                                  (string< (nth 2 a) (nth 2 b))
                                (not (nth 1 a)))))))
              (sort groups (lambda (a b) (string< (name (car a)) (name (car b)))))))))

(defun my/claude-sidebar--icon (name fallback &optional face)
  "Return nerd-icons octicon NAME in FACE, else FALLBACK (no nerd-icons)."
  (if (and (display-graphic-p) (require 'nerd-icons nil t))
      (nerd-icons-octicon name :face face)
    (propertize fallback 'face face)))

(defconst my/claude-sidebar-no-session '(none "⚫" "No session" shadow)
  "Like an entry of `my-claude-status-styles', for a workspace without a session.")

(defun my/claude-sidebar--insert-row (row)
  "Insert the sidebar line for ROW, a (SESSION WORKTREE-P LABEL DIR).
Text properties on the line: `my-claude-dir', `my-claude-session' (nil for a
workspace without a session) and `my-claude-key', which identifies the row
across redraws."
  (pcase-let* ((`(,session ,worktree ,label ,dir) row)
               (`(,key ,icon ,status ,face)
                (if session
                    (my-claude-status (claude-code-ide-mcp-session-buffer session))
                  my/claude-sidebar-no-session))
               (start (point)))
    (insert "   " icon " "
            (if worktree
                (my/claude-sidebar--icon "nf-oct-git_branch" "⎇" 'my/claude-sidebar-worktree)
              " ")
            " "
            (propertize label 'face (when (memq key '(none blocked question error)) face))
            "\n")
    (add-text-properties start (point)
                         `(my-claude-dir ,dir
                           my-claude-session ,session
                           my-claude-key ,(or session dir)
                           help-echo ,(format "%s\n%s" dir status)))))

(defun my/claude-sidebar--render ()
  "Redraw the sidebar in the current buffer."
  (let* ((inhibit-read-only t)
         (groups (my/claude-sidebar--groups))
         (count (cl-loop for group in groups
                         sum (cl-count-if #'car (cdr group)))))
    (erase-buffer)
    ;; The title lives in the buffer rather than the header line, which cannot have
    ;; vertical padding.  A newline in a smaller face makes a thin spacer line.
    (insert (propertize "\n" 'face '(:height 0.5))
            (propertize (format " Claude · %d session%s" count (if (= count 1) "" "s"))
                        'face 'shadow)
            "\n"
            (propertize "\n" 'face '(:height 0.5)))
    (if (null groups)
        (insert (propertize "\n  No workspaces or Claude sessions\n\n  c  start a session\n"
                            'face 'shadow))
      (dolist (group groups)
        (let ((start (point)))
          (insert " " (my/claude-sidebar--icon "nf-oct-repo" "▾" 'my/claude-sidebar-project) " "
                  (propertize (file-name-nondirectory (directory-file-name (car group)))
                              'face 'my/claude-sidebar-project)
                  "\n")
          (put-text-property start (point) 'my-claude-project (car group)))
        (mapc #'my/claude-sidebar--insert-row (cdr group))
        (insert "\n")))))

(defun my/claude-sidebar--key-pos (key)
  "Return the position of the line whose `my-claude-key' is KEY, or nil."
  (when-let* ((match (save-excursion
                       (goto-char (point-min))
                       (text-property-search-forward 'my-claude-key key #'equal))))
    (prop-match-beginning match)))

(defun my/claude-sidebar-refresh ()
  "Redraw the sidebar, keeping each window on the row it was on."
  (interactive)
  (when-let* ((buffer (get-buffer my/claude-sidebar-buffer-name)))
    (with-current-buffer buffer
      (let* ((windows (get-buffer-window-list buffer nil t))
             (keys (mapcar (lambda (window)
                             (get-text-property (window-point window) 'my-claude-key))
                           windows))
             (line (line-number-at-pos)))
        (my/claude-sidebar--render)
        (cl-loop for window in windows
                 for key in keys
                 do (set-window-point
                     window (or (and key (my/claude-sidebar--key-pos key))
                                (save-excursion (goto-char (point-min))
                                                (forward-line (1- line))
                                                (point)))))))))

(defvar my/claude-sidebar--timer nil)

(defun my/claude-sidebar-schedule-refresh (&rest _)
  "Refresh the sidebar shortly, coalescing bursts of session and status changes."
  (when (and (get-buffer my/claude-sidebar-buffer-name)
             (not (timerp my/claude-sidebar--timer)))
    (setq my/claude-sidebar--timer
          (run-with-timer 0.2 nil (lambda ()
                                    (setq my/claude-sidebar--timer nil)
                                    (my/claude-sidebar-refresh))))))

(after! claude-code-ide
  (dolist (fn '(claude-code-ide--start-session
                claude-code-ide--cleanup-session
                claude-code-ide-rename-session))
    (advice-add fn :after #'my/claude-sidebar-schedule-refresh)))

;; Workspaces are rows too, so redraw when one is created, given a project or deleted.
(after! persp-mode
  (dolist (fn '(+workspace-new
                +workspace-delete
                +workspaces-switch-to-project-h))
    (advice-add fn :after #'my/claude-sidebar-schedule-refresh)))

(defun my/claude-sidebar--session-at-point ()
  (or (get-text-property (point) 'my-claude-session)
      (user-error "No Claude session on this line")))

(defun my/claude-sidebar--dir-at-point ()
  (or (get-text-property (point) 'my-claude-dir)
      (user-error "No workspace or Claude session on this line")))

(defun my/claude-sidebar--workspace-name (dir &optional buffer)
  "Return the name of the Doom workspace for the project in DIR, or nil.
Stays in the current workspace if it already holds BUFFER, a session buffer.
Otherwise prefers the workspace Doom opened for DIR (see
`+workspaces-switch-to-project-h'), then any workspace holding BUFFER."
  (when (bound-and-true-p persp-mode)
    (let ((workspaces (+workspace-list)))
      (unless (and buffer (memq buffer (persp-buffers (+workspace-current))))
        (when-let* ((workspace
                     (or (cl-find-if (lambda (workspace)
                                       (let ((root (persp-parameter '+workspace-project workspace)))
                                         (and root (file-equal-p root dir))))
                                     workspaces)
                         (and buffer
                              (cl-find-if (lambda (workspace)
                                            (memq buffer (persp-buffers workspace)))
                                          workspaces)))))
          (persp-name workspace))))))

(defun my/claude-sidebar--switch-workspace (dir &optional buffer)
  "Switch to the workspace for DIR (see `my/claude-sidebar--workspace-name').
Keeps the sidebar open if it was."
  (when-let* ((name (my/claude-sidebar--workspace-name dir buffer)))
    (let ((sidebar (get-buffer-window my/claude-sidebar-buffer-name)))
      (+workspace-switch name)
      ;; Each workspace has its own window layout, so the sidebar would vanish.
      (when (and sidebar (not (get-buffer-window my/claude-sidebar-buffer-name)))
        (my/claude-sidebar--display)))))

(defun my/claude-sidebar--main-window ()
  "Return the most recently used window that is not a (dedicated) side window."
  (or (get-mru-window nil nil t) (selected-window)))

(defun my/claude-sidebar-open ()
  "Show the session at point in the Claude side window and focus it.
Switches to the row's workspace first.  On a workspace without a session, just
switch to it and focus its main window."
  (interactive)
  (let* ((dir (my/claude-sidebar--dir-at-point))
         (session (get-text-property (point) 'my-claude-session))
         (buffer (and session (claude-code-ide-mcp-session-buffer session))))
    (my/claude-sidebar--switch-workspace dir buffer)
    (if buffer
        (let ((window (claude-code-ide--display-buffer-in-side-window buffer)))
          (when (window-live-p window)
            (select-window window)))
      (select-window (my/claude-sidebar--main-window)))))

(defun my/claude-sidebar-mouse-open (event)
  "Select the row clicked in EVENT, like RET.  Clicks off a row do nothing."
  (interactive "e")
  (mouse-set-point event)
  (when (get-text-property (point) 'my-claude-dir)
    (my/claude-sidebar-open)))

(defun my/claude-sidebar-open-in-main-window ()
  "Show the session at point in the most recently used non-side window.
Switches to the row's workspace first.  On a workspace without a session, this
is the same as `my/claude-sidebar-open'."
  (interactive)
  (let* ((dir (my/claude-sidebar--dir-at-point))
         (session (get-text-property (point) 'my-claude-session))
         (buffer (and session (claude-code-ide-mcp-session-buffer session))))
    (my/claude-sidebar--switch-workspace dir buffer)
    (if (null buffer)
        (select-window (my/claude-sidebar--main-window))
      (select-window (or (get-buffer-window buffer)
                         (let ((window (my/claude-sidebar--main-window)))
                           (set-window-buffer window buffer)
                           window)))
      (claude-code-ide--sync-terminal-dimensions buffer (selected-window)))))

(defun my/claude-sidebar-new-session ()
  "Start a new Claude session in the project (or worktree) at point.
Switches to its workspace first, so the session lands there.  Off a row, use the
project of the most recently used window."
  (interactive)
  (let ((dir (or (get-text-property (point) 'my-claude-dir)
                 (get-text-property (point) 'my-claude-project))))
    (when dir
      (my/claude-sidebar--switch-workspace dir))
    (select-window (my/claude-sidebar--main-window))
    (let ((default-directory (or dir default-directory)))
      (claude-code-ide))))

(defun my/claude-sidebar-stop ()
  "Stop the session at point."
  (interactive)
  (let ((session (my/claude-sidebar--session-at-point)))
    (when (y-or-n-p (format "Stop Claude session %s? "
                            (claude-code-ide--session-display-name session)))
      (kill-buffer (claude-code-ide-mcp-session-buffer session)))))

(defun my/claude-sidebar--move (direction)
  "Move to the next session line in DIRECTION (1 or -1)."
  (when-let* ((pos (save-excursion
                     (let (found)
                       (while (and (not found)
                                   (zerop (forward-line direction))
                                   (not (eobp)))
                         (when (get-text-property (point) 'my-claude-dir)
                           (setq found (point))))
                       found))))
    (goto-char pos)))

(defun my/claude-sidebar-next ()
  "Go to the next session."
  (interactive)
  (my/claude-sidebar--move 1))

(defun my/claude-sidebar-previous ()
  "Go to the previous session."
  (interactive)
  (my/claude-sidebar--move -1))

(defun my/claude-sidebar-hard-refresh ()
  "Re-read branches and worktrees, then redraw the sidebar."
  (interactive)
  (clrhash my/claude-sidebar--git-cache)
  (my/claude-sidebar-refresh))

(define-derived-mode my/claude-sidebar-mode special-mode "Claude-Sessions"
  "Sidebar listing the claude-code-ide sessions, grouped by repository."
  (setq-local truncate-lines t
              mode-line-format nil
              revert-buffer-function (lambda (&rest _) (my/claude-sidebar-hard-refresh)))
  (hl-line-mode 1))

(map! :map my/claude-sidebar-mode-map
      "RET" #'my/claude-sidebar-open
      "o"   #'my/claude-sidebar-open-in-main-window
      "c"   #'my/claude-sidebar-new-session
      "D"   #'my/claude-sidebar-stop
      "n"   #'my/claude-sidebar-next
      "p"   #'my/claude-sidebar-previous
      "q"   #'my/claude-sidebar-toggle
      "<mouse-1>" #'my/claude-sidebar-mouse-open
      :nm "<mouse-1>" #'my/claude-sidebar-mouse-open
      :nm "RET" #'my/claude-sidebar-open
      :nm "o"   #'my/claude-sidebar-open-in-main-window
      :nm "c"   #'my/claude-sidebar-new-session
      :nm "D"   #'my/claude-sidebar-stop
      :nm "n"   #'my/claude-sidebar-next
      :nm "p"   #'my/claude-sidebar-previous
      :nm "gr"  #'my/claude-sidebar-hard-refresh
      :nm "q"   #'my/claude-sidebar-toggle)

(defun my/claude-sidebar--display ()
  "Show the sidebar in a left side window, without selecting it.  Return the window."
  (let ((buffer (get-buffer-create my/claude-sidebar-buffer-name)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'my/claude-sidebar-mode)
        (my/claude-sidebar-mode)))
    (my/claude-sidebar-hard-refresh)
    (display-buffer-in-side-window
     buffer `((side . left)
              (slot . 1)
              (window-width . ,my/claude-sidebar-width)
              (preserve-size . (t . nil))
              (window-parameters . ((no-delete-other-windows . t)))))))

(defun my/claude-sidebar-toggle ()
  "Toggle the Claude sessions sidebar on the left."
  (interactive)
  (require 'claude-code-ide)
  (if-let* ((window (get-buffer-window my/claude-sidebar-buffer-name)))
      (delete-window window)
    (let ((window (my/claude-sidebar--display)))
      (select-window window)
      (when (bobp)
        (my/claude-sidebar-next)))))

(map! :leader :desc "Claude sessions sidebar" "o l" #'my/claude-sidebar-toggle)
