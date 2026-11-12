;;; $DOOMDIR/config.el -*- lexical-binding: t; -*-

;; Place your private configuration here! Remember, you do not need to run 'doom
;; sync' after modifying this file!


;; Some functionality uses this to identify you, e.g. GPG configuration, email
;; clients, file templates and snippets. It is optional.
(setq user-full-name "Andreas Knöpfle"
      user-mail-address "andreas.knoepfle@gmail.com")

;; Doom exposes five (optional) variables for controlling fonts in Doom:
;;
;; - `doom-font' -- the primary font to use
;; - `doom-variable-pitch-font' -- a non-monospace font (where applicable)
;; - `doom-big-font' -- used for `doom-big-font-mode'; use this for
;;   presentations or streaming.
;; - `doom-symbol-font' -- for symbols
;; - `doom-serif-font' -- for the `fixed-pitch-serif' face
;;
;; See 'C-h v doom-font' for documentation and more examples of what they
;; accept. For example:

(setq doom-font (font-spec :family "Fira Code" :size 17 :weight 'semi-light)
      doom-variable-pitch-font (font-spec :family "Fira Sans" :size 17))

;; If you or Emacs can't find your font, use 'M-x describe-font' to look them
;; up, `M-x eval-region' to execute elisp code, and 'M-x doom/reload-font' to
;; refresh your font settings. If Emacs still can't find your font, it likely
;; wasn't installed correctly. Font issues are rarely Doom issues!

;; There are two ways to load a theme. Both assume the theme is installed and
;; available. You can either set `doom-theme' or manually load a theme with the
;; `load-theme' function. This is the default:
(setq doom-theme 'doom-molokai)

;; This determines the style of line numbers in effect. If set to `nil', line
;; numbers are disabled. For relative line numbers, set this to `relative'.
(setq display-line-numbers-type t)

;; If you use `org' and don't want your org files in the default location below,
;; change `org-directory'. It must be set before org loads!
(setq org-directory "~/org/")


;; Whenever you reconfigure a package, make sure to wrap your config in an
;; `with-eval-after-load' block, otherwise Doom's defaults may override your
;; settings. E.g.
;;
;;   (with-eval-after-load 'PACKAGE
;;     (setq x y))
;;
;; The exceptions to this rule:
;;
;;   - Setting file/directory variables (like `org-directory')
;;   - Setting variables which explicitly tell you to set them before their
;;     package is loaded (see 'C-h v VARIABLE' to look them up).
;;   - Setting doom variables (which start with 'doom-' or '+').
;;
;; Here are some additional functions/macros that will help you configure Doom.
;;
;; - `load!' for loading external *.el files relative to this one
;; - `add-load-path!' for adding directories to the `load-path', relative to
;;   this file. Emacs searches the `load-path' when you load packages with
;;   `require' or `use-package'.
;; - `map!' for binding new keys
;;
;; To get information about any of these functions/macros, move the cursor over
;; the highlighted symbol at press 'K' (non-evil users must press 'C-c c k').
;; This will open documentation for it, including demos of how they are used.
;; Alternatively, use `C-h o' to look up a symbol (functions, variables, faces,
;; etc).
;;
;; You can also try 'gd' (or 'C-c c d') to jump to their definition and see how
;; they are implemented.

;; Make right option usable for osx features
;; This allows to write german umlauts
(setq-default mac-right-option-modifier nil)

;; set localleader (mode key) to ,
(setq doom-localleader-key ",")

;; start maximized
(add-hook 'window-setup-hook #'toggle-frame-maximized)

;; Define some directores
(setq projectile-project-search-path '(("~/repos" . 2)))

;; Doom's `projectile-dirconfig-file' override (modules/doom/compat/+projectile.el)
;; takes no arguments, but newer projectile calls it with an optional ROOT, which
;; fails with "Wrong number of arguments". Same advice (same name, so it replaces
;; Doom's) with ROOT accepted.
;; TODO: remove together with the projectile pin in packages.el once Doom catches up.
(after! projectile
  (define-advice projectile-dirconfig-file (:override (&optional root) support-dotproject-file)
    "Support a more generic .project file as an alternative to .projectile."
    (let ((proot (or root (projectile-project-root))))
      (cond ((file-exists-p! (or projectile-dirconfig-file ".project") proot))
            ((expand-file-name ".project" proot))))))

(setq deft-directory "~/notes")

;; Go tools (dlv, gopls, ...) live in ~/go/bin and the claude CLI in
;; ~/.local/bin. Emacs started from the GUI doesn't read .zshrc and Doom's env
;; file only has them if `doom sync' ran in a shell that did, so add the
;; directories ourselves.
(dolist (dir (list (expand-file-name ".local/bin" "~")
                   (expand-file-name "go/bin" "~")))
  (add-to-list 'exec-path dir)
  (setenv "PATH" (concat dir path-separator (getenv "PATH"))))

;; Disables auto formatting for ruby
(setq +format-on-save-enabled-modes
      '(not ruby-mode
        js2-mode
        rjsx-mode
        js-mode))

;; Get nice diffs for dooms example config files
;; for comparison on what changed after an update
;;
;; SPC h d i -> diff the init.el
;; SPC h d c -> diff the config.el
(defun doom/ediff-init-and-example ()
  "ediff the current `init.el' with the example in doom-emacs-dir"
  (interactive)
  (ediff-files (concat doom-user-dir "init.el")
               (concat doom-emacs-dir "static/init.example.el")))
(define-key! help-map "di"   #'doom/ediff-init-and-example)
(defun doom/ediff-config-and-example ()
  "ediff the current `config.el' with the example in doom-emacs-dir"
  (interactive)
  (ediff-files (concat doom-user-dir "config.el")
               (concat doom-emacs-dir "static/config.example.el")))
(define-key! help-map "dc"   #'doom/ediff-config-and-example)

;; Copy relative paths
;;
;; SPC f Y
(defun +default/yank-buffer-relative-filename ()
  (interactive)
  (if-let (filename (or buffer-file-name (bound-and-true-p list-buffers-directory)))
      (message (kill-new (file-relative-name filename (projectile-project-root))))
    (error "Couldn't find relative filename in current buffer")))

(map! :leader :desc "Yank buffer relative filename" "f Y" #'+default/yank-buffer-relative-filename)

;; Git worktrees (needs the newer projectile pinned in packages.el)
;;
;; SPC p w   switch worktree (projectile)
;; SPC g w   Magit worktree menu: create, create+branch, visit, move, delete
;; SPC g W   shortcut for create worktree + new branch (c), plus Emacs 31 `vc'
;;           extras Magit lacks: apply/move changes between trees, same-file
;;           switch, kill the other trees' buffers
(map! :leader :desc "Switch worktree" "p w" #'projectile-switch-worktree)
(map! :leader
      :desc "Worktree" "g w" #'magit-worktree
      (:prefix ("g W" . "worktree (vc)")
       :desc "Create worktree + branch"   "c" #'magit-worktree-branch
       :desc "Apply file changes to tree" "a" #'vc-apply-to-other-working-tree
       :desc "Apply all changes to tree"  "A" #'vc-apply-root-to-other-working-tree
       :desc "Same file in other tree"    "w" #'vc-switch-working-tree
       :desc "Kill other trees' buffers"  "k" #'vc-kill-other-working-tree-buffers))

;; Evil multiedit case sensitivity
;; https://github.com/hlissner/evil-multiedit/issues/48
(defun make-evil-multiedit-case-sensitive (fn &rest args)
  (let ((case-fold-search (not iedit-case-sensitive)))
    (apply fn args)))

(use-package! mise
  :config (global-mise-mode))

(advice-add #'evil-multiedit-match-and-next :around #'make-evil-multiedit-case-sensitive)

;; Forge: take the GitHub token from the gh CLI instead of ~/.authinfo.
(defun my/ghub-token-from-gh-cli (host _username package &rest _)
  "Return the gh CLI token for forge's github.com requests, else nil.
Returning nil lets ghub fall back to its normal auth-source lookup."
  (when (and (eq package 'forge)
             (member host '("api.github.com" "github.com")))
    (when-let* ((gh (executable-find "gh"))
                (token (string-trim
                        (with-output-to-string
                          (with-current-buffer standard-output
                            ;; Discard stderr so errors never pose as a token.
                            (call-process gh nil '(t nil) nil
                                          "auth" "token" "--hostname" "github.com"))))))
      (unless (string-empty-p token) token))))

(defun my/ghub-username-from-gh-cli (fn host &optional forge)
  "Call FN, falling back to the gh CLI's github.com login when git has no `github.user'."
  (condition-case err
      (funcall fn host forge)
    (error
     (or (and (eq (or forge 'github) 'github)
              (when-let* ((gh (executable-find "gh"))
                          (user (string-trim
                                 (with-output-to-string
                                   (with-current-buffer standard-output
                                     (call-process gh nil '(t nil) nil
                                                   "config" "get" "user" "-h" "github.com"))))))
                (unless (string-empty-p user) user)))
         (signal (car err) (cdr err))))))

(after! ghub
  (advice-add 'ghub--token :before-until #'my/ghub-token-from-gh-cli)
  (advice-add 'ghub--username :around #'my/ghub-username-from-gh-cli))

;; code-review: reuse forge's credentials (and thus the gh CLI token above).
(after! code-review
  (setq code-review-auth-login-marker 'forge)
  ;; code-review still calls `ghub-graphql', which ghub 5 moved to ghub-legacy.
  (require 'ghub-legacy))

;; claude-code-ide: Claude Code CLI in a ghostel side window, plus an MCP bridge so
;; Claude can query Emacs (xref, imenu, tree-sitter, diagnostics, open buffers).
(defun my/claude-code-ide-toggle-or-start ()
  "Toggle the project's Claude Code window, starting a session if there is none."
  (interactive)
  (require 'claude-code-ide)
  (if (claude-code-ide-mcp--sessions-for-project (claude-code-ide--get-working-directory))
      (claude-code-ide-toggle)
    (claude-code-ide)))

(use-package! claude-code-ide
  :commands (claude-code-ide claude-code-ide-menu claude-code-ide-toggle
                             claude-code-ide-toggle-recent claude-code-ide-switch-to-buffer
                             claude-code-ide-send-prompt claude-code-ide-send-escape
                             claude-code-ide-continue claude-code-ide-resume
                             claude-code-ide-stop claude-code-ide-stop-all
                             claude-code-ide-rename-session claude-code-ide-list-sessions
                             claude-code-ide-insert-at-mentioned claude-code-ide-clear-selection)
  :init
  (map! "C-c C-'" #'claude-code-ide-menu
        :leader
        (:prefix ("l" . "claude")
         :desc "Menu"                    "m" #'claude-code-ide-menu
         :desc "Start"                   "c" #'claude-code-ide
         :desc "Continue last"           "C" #'claude-code-ide-continue
         :desc "Resume past session"     "r" #'claude-code-ide-resume
         :desc "Toggle window"           "l" #'my/claude-code-ide-toggle-or-start
         :desc "Toggle all windows"      "L" #'claude-code-ide-toggle-recent
         :desc "Switch to Claude buffer" "b" #'claude-code-ide-switch-to-buffer
         :desc "List sessions"           "h" #'my/claude-code-ide-list-sessions
         :desc "Rename session"          "R" #'claude-code-ide-rename-session
         :desc "Send prompt"             "s" #'claude-code-ide-send-prompt
         :desc "Send selection"          "i" #'claude-code-ide-insert-at-mentioned
         :desc "Clear editor context"    "X" #'claude-code-ide-clear-selection
         :desc "Interrupt (ESC)"         "x" #'claude-code-ide-send-escape
         :desc "Set model"               "o" (cmd! (claude-code-ide-send-prompt "/model"))
         :desc "Usage"                   "u" (cmd! (claude-code-ide-send-prompt "/usage"))
         :desc "Clear conversation"      "z" (cmd! (claude-code-ide-send-prompt "/clear"))
         :desc "Compact conversation"    "Z" (cmd! (claude-code-ide-send-prompt "/compact"))
         :desc "Stop"                    "k" #'claude-code-ide-stop
         :desc "Stop all"                "K" #'claude-code-ide-stop-all))
  :config
  (setq claude-code-ide-terminal-backend 'ghostel
        claude-code-ide-enable-mcp-server t
        claude-code-ide-diagnostics-backend 'flycheck
        claude-code-ide-window-side 'right
        claude-code-ide-window-width 100)
  (claude-code-ide-emacs-tools-setup))

;; claude-code-ide strongly dedicates its side window, so anything that swaps the
;; buffer in it (deleting a workspace, closing/switching buffers from the Claude window)
;; errors with "Window is dedicated to ...".  Weak dedication still keeps unrelated
;; `display-buffer' calls out of the window but allows explicit buffer changes.
(after! claude-code-ide
  (advice-add #'claude-code-ide--display-buffer-in-side-window :filter-return
              (lambda (window)
                (when (window-live-p window)
                  (set-window-dedicated-p window 'side))
                window)))

;; Every instance gets its own side-window slot by default, so `SPC l h' stacks Claude windows
;; on top of each other.  Give all instances slot 0 so they share one window and
;; `display-buffer' just swaps the buffer in it (works because the window is weakly dedicated
;; above).  Remove this advice to get one window per instance again.
(after! claude-code-ide
  (advice-add #'claude-code-ide--assign-window-slot :override (lambda (&rest _) 0)))

;; `claude-code-ide-list-sessions' always shows the picked session in the Claude side window.
;; For `SPC l h' show it in the current window instead (or focus it if it is already visible).
(defun my/claude-code-ide-list-sessions ()
  "Pick a Claude session and show its buffer in the selected window."
  (interactive)
  (cl-letf (((symbol-function 'claude-code-ide--display-buffer-in-side-window)
             (lambda (buffer)
               (let ((window (or (get-buffer-window buffer)
                                 (progn (switch-to-buffer buffer)
                                        (selected-window)))))
                 (claude-code-ide--sync-terminal-dimensions buffer window)
                 window))))
    (claude-code-ide-list-sessions)))

;; The MCP bridge's websocket server accepts each client connection without :noquery, and
;; web-server.el's listener has none either, so quitting Emacs asks "Active processes
;; exist; kill them?".  They are only network sockets that die with Emacs.
(after! websocket
  (advice-add #'websocket-server-accept :after
              (lambda (_server client _message)
                (set-process-query-on-exit-flag client nil))))
(after! web-server
  (advice-add #'ws-start :filter-return
              (lambda (server)
                (set-process-query-on-exit-flag (ws-process server) nil)
                server)))

;; evil-ghostel: the first ESC leaves insert state; in normal state nothing else uses ESC
;; so forward it to the terminal (Claude Code dialogs, interrupt).
(after! evil-ghostel
  (evil-define-key* 'normal evil-ghostel-mode-map
    (kbd "<escape>") (cmd! (ghostel-send-key "escape"))))

;; Claude status in the ghostel mode line.  Claude Code sends OSC 9;4 progress (indeterminate
;; while working, removed when done) and, 6s after a permission dialog opens (hardcoded in
;; Claude Code), an OSC notification "Claude needs your permission ...".
(defvar-local my-claude-status nil
  "State of the Claude Code agent in this buffer: nil, processing, permission or done.")

(defun my-claude-set-status (status)
  "Set `my-claude-status' to STATUS and show it in the mode line.
Only acts in claude-code-ide buffers; other ghostel buffers show no progress."
  (when (bound-and-true-p claude-code-ide--session)
    (setq my-claude-status status
          ghostel--mode-line-progress
          (pcase status
            ('processing (propertize " 🤖 Claude: Thinking " 'face '(:foreground "orange" :weight bold)))
            ('permission (propertize " 🚨 Claude: Needs Review " 'face '(:foreground "red" :weight bold)))
            ('done       (propertize " 🟢 Claude: Done " 'face '(:foreground "green")))))
    (ghostel--mode-line-refresh)))

(defun my-claude-progress (state _progress)
  "Map an OSC 9;4 STATE to `my-claude-status'; a pending permission outranks `indeterminate'."
  (pcase state
    ('indeterminate (unless (eq my-claude-status 'permission)
                      (my-claude-set-status 'processing)))
    ('remove (my-claude-set-status 'done))))

(defun my-claude-notify (title body)
  "Flag a permission request from Claude Code, then notify as usual."
  (when (string-match-p "needs your permission" body)
    (my-claude-set-status 'permission))
  (ghostel-default-notify title body))

(after! ghostel
  ;; Doom hides the mode line in ghostel buffers, which would hide the status.
  (remove-hook 'ghostel-mode-hook #'mode-line-invisible-mode)
  (setq ghostel-progress-function #'my-claude-progress
        ghostel-notification-function #'my-claude-notify)
  ;; Typing into the terminal answers the prompt, so Claude resumes.
  (advice-add #'ghostel--on-user-input :after
              (defun my-claude-clear-permission-a ()
                (when (eq my-claude-status 'permission)
                  (my-claude-set-status 'processing)))))
