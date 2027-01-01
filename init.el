;; also set in pre-early-init.el, but neomacs (0.0.22) skips early-init.el,
;; so set it here too: it must exist before lsp-mode loads
(setenv "LSP_USE_PLISTS" "true")


(tool-bar-mode -1)
(menu-bar-mode -1)
(scroll-bar-mode -1)
(require 'package)
(add-to-list 'package-archives
	     '("melpa" . "https://melpa.org/packages/") t)
 
(package-initialize)
(when (not package-archive-contents)
  (package-refresh-contents))

(defvar myPackages
	'(better-defaults)
	)

(mapc #'(lambda (package)
	  (unless (package-installed-p package)
	    (package-install package)))
	    myPackages)

(custom-set-variables
 '(display-line-numbers 'relative)
 '(package-selected-packages
   '(au-themes better-defaults diff-review evil
	       evil-collection lsp-mode lsp-pyright lsp-ui magit
	       rust-mode taxy-magit-section treemacs treemacs-evil
	       vertico))
 '(package-vc-selected-packages
   '((au-themes :url "https://github.com/szymonwilczek/au-themes")
     (diff-review :url "https://github.com/xiaoxinghu/diff-review"))))
(custom-set-faces
 ;; custom-set-faces was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 )


(setq inhibit-startup-message t)

(use-package evil
  :ensure t
  :init                                  
  (setq evil-want-keybinding nil         
        evil-want-C-u-scroll t           
        evil-undo-system 'undo-redo
        evil-insert-state-cursor 'box)   ; keep block cursor in insert mode
  :config                                
  (evil-mode 1))


(use-package treemacs
 :ensure t
 :custom
 ;; show the .git folder too (treemacs hides it even when dotfiles are shown)
 (treemacs-hide-dot-git-directory nil)
 (treemacs-show-hidden-files t)
 :config
  (evil-define-key 'normal 'global
    (kbd ", n") #'treemacs-select-window
    (kbd ", d") #'treemacs-select-directory
    )
)

; lsp configuration
(use-package lsp-pyright
  :ensure t
  :custom (lsp-pyright-langserver-command "basedpyright") ;; or basedpyright
  :hook (python-mode . (lambda ()
                          (require 'lsp-pyright)
			  (prettify-symbols-mode 1)
			  (lsp-deferred)))  ; start the server once the buffer is visible
  )

(defun my/lsp-completion-styles ()
  "In lsp buffers, complete only with lsp-mode's own `lsp-passthrough' style.
Otherwise, when it finds nothing, emacs falls back to the global
`completion-styles' (orderless, basic) and each fallback can send
rust-analyzer another request and wait for it."
  (if lsp-completion-mode
      (setq-local completion-styles '(lsp-passthrough))
    (kill-local-variable 'completion-styles)))

(use-package lsp-mode
  :ensure t
  :custom
  (lsp-completion-provider :none)   ; corfu shows lsp's completions; don't set up company
  (lsp-use-plists t)                 ; must match LSP_USE_PLISTS in early-init.el
  ;; rust-analyzer runs cargo with --locked: it never rewrites Cargo.lock
  ;; (after adding a dep to Cargo.toml, run cargo build in a terminal once)
  (lsp-rust-analyzer-cargo-extra-args ["--locked"])   ; cargo metadata, build scripts
  (lsp-rust-analyzer-cargo-watch-args ["--locked"])   ; cargo check on save
  :hook
  (lsp-completion-mode . my/lsp-completion-styles)
  :config
  (setq lsp-inlay-hint-enable t)
  ;; read up to 1MB from the server per chunk (default 64KB)
  (setq read-process-output-max (* 1024 1024))
  )

;; rust-glancer: lightweight rust server, used instead of rust-analyzer.
;; to go back: (setq lsp-disabled-clients '(rust-glancer)) and restart
(defun my/rust-glancer-refresh-hints (workspace _params)
  "Ask again for inlay hints in the visible buffers of WORKSPACE.
Runs when the server is ready and when it says the types changed."
  (dolist (buf (lsp--workspace-buffers workspace))
    (when-let* (((buffer-live-p buf))
                (win (get-buffer-window buf 'visible)))
      (with-selected-window win
        (when (bound-and-true-p lsp-inlay-hints-mode)
          (lsp--update-inlay-hints)))))
  nil)

(defun my/rust-glancer-status (workspace params)
  "Get the first inlay hints once the server has loaded WORKSPACE.
PARAMS has its :state, such as indexing or ready."
  (when (equal (plist-get params :state) "ready")
    (my/rust-glancer-refresh-hints workspace params)))

(defun my/rust-glancer-starting-p (_format &rest args)
  "Non-nil if ARGS is rust-glancer saying it is still loading a file.
lsp-mode asks for things right after opening it, a bit too early."
  (and (stringp (car args))
       (string-search "analysis route is still being resolved" (car args))))

(with-eval-after-load 'lsp-mode
  (lsp-register-client
   (make-lsp-client
    :new-connection (lsp-stdio-connection '("rust-glancer" "lsp"))
    :activation-fn (lsp-activate-on "rust")
    :priority 2                         ; rust-analyzer has 1, highest wins
    ;; cargo errors are off by default in rust-glancer
    :initialization-options '(:diagnostics (:onSave t :command "check"))
    :library-folders-fn
    (lambda (_) '("~/.cargo/registry/src" "~/.cargo/git" "/usr/lib/rustlib/src"))
    ;; lsp-mode doesn't know these two messages
    :notification-handlers (ht ("rust-glancer/activeWorkspaceChanged" #'my/rust-glancer-status))
    :request-handlers (ht ("workspace/inlayHint/refresh" #'my/rust-glancer-refresh-hints))
    :server-id 'rust-glancer))
  ;; don't show that message
  (advice-add 'lsp--warn :before-until #'my/rust-glancer-starting-p))

;; snippet engine: lets lsp servers send completions with placeholders
;; (fn args, postfix .match/.if, struct fields); no snippet collection needed
(use-package yasnippet
  :ensure t
  :config
  (yas-global-mode 1))

;; popup look (corfu, vertico): see-through with a frosted blur behind them.
;; try values live with M-x my/blur-play, then write the ones you like here.
;; without neomacs' blur (0.0.23+) popups stay opaque, else the code behind
;; shows through sharp
(defvar my/blur-p (boundp 'neomacs-effect-backdrop-blur))
(defvar my/blur-radius 16.0 "Blur strength behind popups, 1 to 128.")
(defvar my/popup-alpha (if my/blur-p 70 100)
  "Popup background opacity: 100 is solid, lower shows more blur.")

;; completion popup while typing, fed by lsp (completion-at-point)
(use-package corfu
  :ensure t
  :custom
  (corfu-auto t)          ; pop up automatically while typing
  ;; each popup asks rust-analyzer and emacs waits for the answer;
  ;; 0.1s / 2 chars asked on almost every pause and caused the lag
  (corfu-auto-delay 0.4)  ; after a 0.4s pause
  (corfu-auto-prefix 3)   ; once 3 characters are typed
  (corfu-cycle t)         ; wrap around at the end of the list  (corfu-popupinfo-delay '(0.3 . 0.1)) ; docs beside the popup for the selected item
  :config
  ;; popups are child frames: without this they inherit the frame's
  ;; alpha-background (75)
  (add-to-list 'corfu--frame-parameters (cons 'alpha-background my/popup-alpha))
  (global-corfu-mode 1)
  (corfu-popupinfo-mode 1))

(defun my/lsp-ui-peek-goto ()
  "Open the selected peek result here if it is in this file, else in a new window.
The new window is split off to the right of the current one, so every gd into
another file opens its own window and never replaces a buffer already shown."
  (interactive)
  (let ((file (plist-get (lsp-ui-peek--get-selection) :file)))
    (if (and file buffer-file-name (file-equal-p file buffer-file-name))
        (lsp-ui-peek--goto-xref)
      (let ((xref (lsp-ui-peek--get-selection)))
        (lsp-ui-peek--abort)
        (select-window (split-window-right))
        (balance-windows)
        (lsp-ui-peek--goto-xref xref)))))

(use-package lsp-ui
  :ensure t
  :custom
  (lsp-ui-doc-show-with-cursor t)
  (lsp-ui-sideline-show-diagnostics nil) ; flymake shows them on every line (below)
  (lsp-ui-peek-always-show t)            ; popup even for one result, so RET below applies
  :config
  (evil-define-key 'normal lsp-ui-mode-map
    (kbd "gd") #'lsp-ui-peek-find-definitions
    (kbd "gr") #'lsp-ui-peek-find-references)
  ;; in the peek popup: RET opens the result in this window when it is in the
  ;; same file, else in the other window; M-RET always in this one
  ;; (the popup uses a transient map, which sits above evil, so plain define-key works)
  (define-key lsp-ui-peek-mode-map (kbd "RET") #'my/lsp-ui-peek-goto)
  (define-key lsp-ui-peek-mode-map (kbd "M-RET") #'lsp-ui-peek--goto-xref)
  ;; docs popup: no line numbers (display-line-numbers is on everywhere)
  (add-hook 'lsp-ui-doc-frame-mode-hook
            (lambda () (setq-local display-line-numbers nil)))
  ;; and no separator lines: neomacs draws the 1px line as a full-height bar
  (advice-add 'lsp-ui-doc--handle-hr-lines :override #'my/lsp-ui-doc-drop-hr))

(defun my/lsp-ui-doc-drop-hr ()
  "Delete markdown separator lines; the blank lines around them stay."
  (let ((pos (point-min)))
    (while (setq pos (text-property-not-all pos (point-max) 'markdown-hr nil))
      (goto-char pos)
      (delete-region (pos-bol) (min (point-max) (1+ (pos-eol))))
      (setq pos (point)))))


(use-package rust-mode
  :ensure t
  :hook (rust-mode .
		   (lambda () (setq indent-tabs-mode 1) (prettify-symbols-mode 1)  (lsp) )
		   )
  :custom
  ;; format with the 2024 style, same as cargo fmt for edition 2024 crates
  (rust-rustfmt-switches '("--edition" "2024"))
  :config
  (setq rust-format-on-save 1)
  )

;; keep file~ backups in one folder instead of next to every file
(setq backup-directory-alist
      `(("." . ,(expand-file-name "backups" user-emacs-directory))))

;; flymake diagnostics list: open with ", e", shown in a bottom side window
(add-to-list 'display-buffer-alist
             '("\\*Flymake diagnostics"
               (display-buffer-in-side-window)
               (side . bottom)
               (window-height . 0.4)))

(defun my/toggle-flymake-diagnostics ()
  "Close the flymake diagnostics panel if it is open, otherwise open it."
  (interactive)
  (let ((wins (seq-filter (lambda (w)
                            (string-prefix-p "*Flymake diagnostics"
                                             (buffer-name (window-buffer w))))
                          (window-list))))
    (if wins
        (mapc #'delete-window wins)
      (flymake-show-buffer-diagnostics))))

(evil-define-key 'normal 'global
  (kbd ", e") #'my/toggle-flymake-diagnostics)

;; show every error/warning message at the end of its line, always,
;; without moving the cursor onto it (built into flymake since Emacs 30)
(use-package flymake
  :custom
  (flymake-show-diagnostics-at-end-of-line t))


(use-package treemacs-nerd-icons
  :ensure t
  :after treemacs
  :custom-face
  ;; folders + chevrons share this face (grey by default)
  (treemacs-nerd-icons-file-face ((t (:foreground "#7aa2f7"))))
  (treemacs-nerd-icons-root-face ((t (:foreground "#e0af68"))))
  :config
  (treemacs-load-theme "nerd-icons"))

(use-package treemacs-evil
  :ensure t
  :after (treemacs evil)
  :config
  ;; "w" opens treemacs' set-width prompt; never wanted, unbind it
  ;; (treemacs-mode-map binds it too, for when evil isn't active)
  (define-key evil-treemacs-state-map (kbd "w") nil)
  (define-key treemacs-mode-map (kbd "w") nil))

(use-package evil-collection
  :ensure t
  :after evil
  :config
  (evil-collection-init))

;; completion: vertical list (vertico), any-order matching (orderless),
;; shown in a floating box at the frame centre (vertico-posframe)
(use-package vertico
  :ensure t
  :config
  (vertico-mode 1))

(use-package orderless
  :ensure t
  :custom
  (completion-styles '(orderless basic)))

(use-package vertico-posframe
  :ensure t
  :after vertico
  :custom
  ;; child frame: same opacity as the corfu popup (else it inherits alpha 75)
  (vertico-posframe-parameters (list (cons 'alpha-background my/popup-alpha)))
  ;; default size is 62% of the frame wide and vertico-count + 1 rows tall
  (vertico-count 15)
  (vertico-posframe-size-function
   (lambda (_buffer)
     (list :min-width (round (* (frame-width) 0.8))
           :min-height (1+ vertico-count))))
  :config
  (vertico-posframe-mode 1))

(defun my/treemacs-dir ()
  "The directory shown in treemacs, or nil."
  (let ((tp (and (fboundp 'treemacs-current-workspace)
                 (car (treemacs-workspace->projects (treemacs-current-workspace))))))
    (and tp (file-name-as-directory (treemacs-project->path tp)))))

(defun my/files-under (dir)
  "Files under DIR, relative to it: dotfiles and .git/ included,
.gitignore'd files (target/, node_modules/ ...) left out.
rg skips .git/ even with --hidden, so it is listed in a second call."
  (let ((default-directory dir))
    (append (process-lines "rg" "--files" "--hidden")
            (and (file-directory-p ".git")
                 (process-lines "rg" "--files" "--hidden" ".git")))))

(defun my/find-file-under (dir)
  "Fuzzy-find a file anywhere under DIR (hidden files included)."
  (let* ((dir (file-name-as-directory (expand-file-name dir)))
         (file (completing-read (format "Find file in %s: "
                                        (abbreviate-file-name dir))
                                (my/files-under dir) nil t)))
    (find-file (expand-file-name file dir))))

(defun my/leave-side-window ()
  "If treemacs or another side window is selected, select the last editing window.
Files picked afterwards then open there and keep the focus."
  (when (or (window-dedicated-p) (window-parameter nil 'window-side))
    (when-let* ((w (get-mru-window nil nil t)))
      (select-window w))))

(defun my/in-side-window-p ()
  "Non-nil when the selected window is treemacs or another side window."
  (or (window-dedicated-p) (window-parameter nil 'window-side)))

(defun my/buffer-project-root ()
  "Root of the current buffer's project, or nil."
  (when-let* ((pr (project-current nil)))
    (project-root pr)))

(defun my/find-file ()
  "Fuzzy-find a file.
From an editing buffer: under that buffer's project.
From treemacs (or when the buffer has no project): under the treemacs directory."
  (interactive)
  (let* ((from-side (my/in-side-window-p))
         (_ (my/leave-side-window))
         (dir (or (and (not from-side) (my/buffer-project-root))
                  (my/treemacs-dir)
                  (my/buffer-project-root))))
    (if dir
        (my/find-file-under dir)
      (project-find-file))))

(defun my/find-file-in-other-dir (dir)
  "Pick any directory, then fuzzy-find a file under it.
The prompt starts at the current buffer's folder, or at the treemacs
directory when called from treemacs."
  (interactive
   (let* ((from-side (my/in-side-window-p))
          (_ (my/leave-side-window))
          (start (if from-side (my/treemacs-dir) default-directory)))
     (list (read-directory-name "Find in directory: " start))))
  (my/find-file-under dir))

;; ", f" finds a file in the project of the buffer you are editing
;;       (from treemacs: under the treemacs directory, ", d" to change it)
;; ", g" asks for a directory first, starting at the current buffer's folder
(evil-define-key 'normal 'global
  (kbd ", f") #'my/find-file
  (kbd ", g") #'my/find-file-in-other-dir)

;; ":q" (also ":wq", "ZZ") in the last editing window doesn't quit emacs:
;; it closes the file and shows the next open file, or *scratch* when no file
;; is left; ":q" in that *scratch* quits emacs as before
(defun my/file-buffers ()
  "Buffers visiting a file, most recently used first."
  (seq-filter #'buffer-file-name (buffer-list)))

(defun my/quit-keep-scratch (quit &optional force)
  "Around advice for `evil-quit'.  FORCE is the ! of :q!."
  (let ((last-window (and (not (window-parameter nil 'window-side))
                          (eq (selected-window) (window-main-window)))))
    (if (or (not last-window)
            (bound-and-true-p server-buffer-clients)    ; emacsclient: finish as usual
            (and (equal (buffer-name) "*scratch*")
                 (not (delq (current-buffer) (my/file-buffers)))))
        (funcall quit force)
      (when (if (buffer-file-name)
                (progn (when force (set-buffer-modified-p nil))
                       (kill-buffer))          ; nil if you cancel the save prompt
              (bury-buffer)
              t)
        (switch-to-buffer (or (car (delq (current-buffer) (my/file-buffers)))
                              (car (my/file-buffers))
                              (get-scratch-buffer-create)))))))

(advice-add 'evil-quit :around #'my/quit-keep-scratch)

;; Ctrl+Shift+P runs a command by name, like the VS Code command palette
(global-set-key (kbd "C-S-p") #'execute-extended-command)

;; H / L (normal mode) move to the window on the left / right
(evil-define-key '(normal motion) 'global
  (kbd "H") #'windmove-left
  (kbd "L") #'windmove-right
  (kbd "K") #'windmove-up
  (kbd "J") #'windmove-down)


;; search: ", s" in this file, ", x" across the whole project (ripgrep),
;; both live in the floating vertico box with a preview as you move
(use-package consult
  :ensure t
  :custom
  ;; search dotfiles too (rg still skips .git/ and .gitignore'd files)
  (consult-ripgrep-args
   "rg --null --line-buffered --color=never --max-columns=1000 --path-separator /\
   --smart-case --no-heading --with-filename --line-number --search-zip --hidden"))

(defun my/search-project ()
  "Live ripgrep search across the project of the buffer you are editing."
  (interactive)
  (my/leave-side-window)
  (consult-ripgrep))

(evil-define-key 'normal 'global
  (kbd ", s") #'consult-line
  (kbd ", x") #'my/search-project)

(defun my/diff-review-pick-base ()
  "Ask which branch a new review compares against.
Lists local and remote branches; the default is dev when the repo has
one, else the repo's default branch (origin/HEAD, main or master)."
  (let* ((branches (process-lines "git" "for-each-ref" "--format=%(refname:short)"
                                  "refs/heads" "refs/remotes"))
         (branches (seq-remove (lambda (b) (string-suffix-p "/HEAD" b)) branches))
         (default (if (member "dev" branches) "dev" (diff-review-default-branch))))
    (completing-read (format "Review against (default %s): " default)
                     branches nil nil nil nil default)))

(defun my/diff-review-branch (branch)
  "Review BRANCH, picked from all local branches (default: the current one).
`diff-review-branch' only lists branches other worktrees have checked out."
  (interactive
   (let ((current (car (process-lines "git" "branch" "--show-current"))))
     (list (completing-read (format "Review branch (default %s): " current)
                            (process-lines "git" "for-each-ref"
                                           "--format=%(refname:short)" "refs/heads")
                            nil nil nil nil current))))
  (diff-review-branch branch))

(defun my/diff-review-worktree ()
  "Review this worktree's uncommitted changes (and its commits) against a base.
`diff-review-branch' only sees commits.  The review file is
review/worktree/BRANCH.json in the git directory; delete it to pick a new base."
  (interactive)
  (let* ((root (diff-review--root-here))
         (branch (car (process-lines "git" "branch" "--show-current"))))
    (diff-review-find-file
     (expand-file-name (concat "review/worktree/" branch ".json")
                       (diff-review--common-dir root))
     root)))

;; review a branch like a PR page; the base is asked for each new review
;; (an existing review keeps the base in its JSON, C-c C-c to edit it)
(use-package diff-review
  :vc (:url "https://github.com/xiaoxinghu/diff-review" :rev :newest)
  :custom
  (diff-review-default-base #'my/diff-review-pick-base)
  :config
  ;; ", c" / ", v": next / previous hunk in a file under review
  (evil-define-key 'normal diff-review-file-mode-map
    (kbd ", c") #'diff-review-next-hunk
    (kbd ", v") #'diff-review-previous-hunk))

;; mark added / changed / deleted lines (since the last commit) in the fringe,
;; in every file tracked by git
(use-package diff-hl
  :ensure t
  :demand t                    ; :hook alone would delay loading it
  :hook (magit-post-refresh . diff-hl-magit-post-refresh) ; update after a commit in magit
  :custom
  (diff-hl-draw-borders nil)
  (diff-hl-fringe-bmp-function (lambda (_type _pos) 'my/diff-hl-bar))
  :config
  ;; a solid bar 3 pixels wide, repeated down the whole line (a wider bitmap
  ;; shows as a black strip in neomacs with a transparent frame)
  (when (fboundp 'define-fringe-bitmap)
    (define-fringe-bitmap 'my/diff-hl-bar [#b111] nil 3 '(center t)))
  (global-diff-hl-mode 1)
  (diff-hl-flydiff-mode 1)    ; update while typing, not only on save
  ;; ", c" / ", v": next / previous change
  (evil-define-key 'normal 'global
    (kbd ", c") #'diff-hl-next-hunk
    (kbd ", v") #'diff-hl-previous-hunk))

;; inline git blame on the current line, like Zed: after a short pause (not in
;; insert state), "author, 3 days ago • commit summary" shows dimmed at the end
;; of the line.  Unsaved edits count (the buffer is sent to git, not the file).
;; Skipped on lines that show a flymake diagnostic.  ", B" toggles it.
(defface my/blame-face '((t :inherit shadow :slant italic))
  "Face for the inline git blame text.")

(defvar my/blame-delay 0.6 "Idle seconds before the blame shows.")
(defvar my/blame--overlay nil)
(defvar my/blame--tick nil)
(defvar my/blame--timer nil)
(defvar my/blame--process nil)
(defvar my/blame--user 'unset)
(defvar-local my/blame--root-cache nil)

(defun my/blame--root ()
  (unless my/blame--root-cache
    (setq my/blame--root-cache
          (or (locate-dominating-file buffer-file-name ".git") 'none)))
  (and (stringp my/blame--root-cache) my/blame--root-cache))

(defun my/blame--wanted-p ()
  (and buffer-file-name
       (not (file-remote-p buffer-file-name))
       (not (memq (bound-and-true-p evil-state) '(insert replace)))
       (not (and (bound-and-true-p flymake-mode)
                 (flymake-diagnostics (line-beginning-position)
                                      (line-end-position))))
       (my/blame--root)))

(defun my/blame--clear ()
  (when (overlayp my/blame--overlay) (delete-overlay my/blame--overlay))
  (setq my/blame--overlay nil)
  (when (process-live-p my/blame--process) (delete-process my/blame--process)))

(defun my/blame--ago (time)
  (let ((s (float-time (time-subtract nil time))))
    (if (< s 60)
        "just now"
      (let* ((u (seq-find (lambda (u) (>= s (car u)))
                          '((31536000 . "year") (2592000 . "month")
                            (604800 . "week") (86400 . "day")
                            (3600 . "hour") (60 . "minute"))))
             (n (floor s (car u))))
        (format "%d %s%s ago" n (cdr u) (if (= n 1) "" "s"))))))

(defun my/blame--format (out)
  "Turn `git blame --porcelain' OUT for one line into the text to show."
  (let (sha author time summary)
    (dolist (l (split-string out "\n"))
      (cond ((and (null sha) (string-match "\\`\\([0-9a-f]\\{40,64\\}\\) " l))
             (setq sha (match-string 1 l)))
            ((string-prefix-p "author " l) (setq author (substring l 7)))
            ((string-prefix-p "author-time " l)
             (setq time (string-to-number (substring l 12))))
            ((string-prefix-p "summary " l) (setq summary (substring l 8)))))
    (when (eq my/blame--user 'unset)
      (setq my/blame--user (car (ignore-errors
                                  (process-lines "git" "config" "user.name")))))
    (cond ((null sha) nil)
          ((string-match-p "\\`0+\\'" sha) "You, uncommitted changes")
          (t (format "%s, %s • %s"
                     (if (equal author my/blame--user) "You" author)
                     (my/blame--ago time) summary)))))

(defun my/blame--show (buf win line tick out)
  (when (and (buffer-live-p buf) (eq win (selected-window))
             (eq buf (window-buffer win)))
    (with-current-buffer buf
      (when-let* (((= tick (buffer-chars-modified-tick)))
                  ((= line (line-number-at-pos)))
                  ((my/blame--wanted-p))
                  (text (my/blame--format out)))
        (my/blame--clear)
        (let* ((eol (line-end-position))
               (ov (make-overlay eol eol nil t t)))
          (overlay-put ov 'window win)
          ;; 'cursor keeps the cursor before the text on an empty line
          (overlay-put ov 'after-string
                       (concat (propertize "    " 'cursor t)
                               (propertize text 'face 'my/blame-face)))
          (setq my/blame--overlay ov
                my/blame--tick tick))))))

(defun my/blame--filter (p s)
  (process-put p 'out (concat (process-get p 'out) s)))

(defun my/blame--sentinel (p _event)
  (when (and (eq (process-status p) 'exit) (zerop (process-exit-status p)))
    (apply #'my/blame--show
           (append (process-get p 'args) (list (process-get p 'out))))))

(defun my/blame--request (buf)
  (when (and (buffer-live-p buf) (eq buf (window-buffer (selected-window))))
    (with-current-buffer buf
      (when (my/blame--wanted-p)
        ;; no closures: init.el has no lexical-binding, so the request's
        ;; details ride on the process itself
        (let ((default-directory (my/blame--root))
              (line (line-number-at-pos)))
          (when (process-live-p my/blame--process)
            (delete-process my/blame--process))
          (setq my/blame--process
                (make-process
                 :name "inline-blame" :noquery t
                 :connection-type 'pipe :coding 'utf-8
                 :command (list "git" "blame" "--porcelain"
                                "-L" (format "%d,%d" line line)
                                "--contents" "-" "--" buffer-file-name)
                 :filter #'my/blame--filter
                 :sentinel #'my/blame--sentinel))
          (process-put my/blame--process 'args
                       (list buf (selected-window) line
                             (buffer-chars-modified-tick)))
          (process-put my/blame--process 'out "")
          (save-restriction
            (widen)
            (process-send-region my/blame--process (point-min) (point-max)))
          (process-send-eof my/blame--process))))))

(defun my/blame--post-command ()
  (when (timerp my/blame--timer) (cancel-timer my/blame--timer))
  (let ((ov my/blame--overlay))
    ;; keep the blame while still on the same unchanged line
    (unless (and ov (eq (overlay-buffer ov) (current-buffer))
                 (eq (overlay-get ov 'window) (selected-window))
                 (= (overlay-start ov) (line-end-position))
                 (eql my/blame--tick (buffer-chars-modified-tick))
                 (my/blame--wanted-p))
      (my/blame--clear)
      (setq my/blame--timer
            (run-with-idle-timer my/blame-delay nil
                                 #'my/blame--request (current-buffer))))))

(define-minor-mode my/inline-blame-mode
  "Show git blame for the current line at its end, like Zed."
  :global t
  (if my/inline-blame-mode
      (add-hook 'post-command-hook #'my/blame--post-command)
    (remove-hook 'post-command-hook #'my/blame--post-command)
    (when (timerp my/blame--timer) (cancel-timer my/blame--timer))
    (my/blame--clear)))
(my/inline-blame-mode 1)
(evil-define-key 'normal 'global (kbd ", B") #'my/inline-blame-mode)

;; terminal inside emacs, in panels like VS Code: one at the bottom, one on the right.
;; ", t" shows/hides all terminals (starts one at the bottom if none),
;; ", T" adds a terminal to the panel you are in (bottom: to the right of
;;       the others, right panel: below them); sizes stay equal,
;; ", R" adds a terminal to the right panel,
;; ", m" moves the current terminal to the other panel,
;; ", z" lets the current terminal fill its panel (again: show all),
;; ", =" / ", -" make the panel you are in bigger / smaller.
;; new terminals start in the treemacs directory when treemacs is open.
;; evil-collection starts it in insert state; Esc goes to evil,
;; C-c C-z toggles sending Esc to the program instead (for vim, htop)
(use-package eat
  :ensure t
  :custom
  (eat-kill-buffer-on-exit t)   ; close the buffer when the shell exits
  :config
  ;; eshell can run full-screen programs through eat too
  (eat-eshell-mode 1))

;; i / a / I / A on the shell's input line start typing at evil's cursor.
;; the shell owns the real cursor and never sees evil motions, so send it the
;; arrow keys that bring it there; anywhere else (old output, full-screen
;; programs) insert state just goes back to the shell's cursor.
(defun my/eat-input-bounds (cursor)
  "Start and end of the input line holding CURSOR, following wrapped lines."
  (save-excursion
    (let (beg end)
      (goto-char cursor)
      (while (progn (setq beg (pos-bol))
                    (and (> beg (point-min))
                         (get-text-property (1- beg) 'eat--t-wrap-line)))
        (goto-char (1- beg)))
      (goto-char cursor)
      (while (progn (setq end (pos-eol))
                    (and (< end (point-max))
                         (get-text-property end 'eat--t-wrap-line)))
        (goto-char (1+ end)))
      ;; the screen can be padded with blanks after the input
      (goto-char end)
      (skip-chars-backward " " cursor)
      (setq end (point))
      ;; start after the prompt, when shell integration marked it
      (goto-char cursor)
      (while (and (> (point) beg)
                  (not (get-text-property (1- (point)) 'eat--shell-prompt-end)))
        (backward-char))
      ;; starship drops those marks, so also look for a prompt symbol
      (when (and (= (point) beg) (looking-at "[❯>$#%] ")
                 (<= (match-end 0) cursor))
        (goto-char (match-end 0)))
      (cons (point) end))))

(defun my/eat-count-chars (beg end)
  "Arrow presses between BEG and END: skip wrap newlines and wide-char filler."
  (let ((n 0))
    (while (< beg end)
      (unless (or (get-text-property beg 'eat--t-wrap-line)
                  (get-text-property beg 'eat--t-invisible-space))
        (setq n (1+ n)))
      (setq beg (1+ beg)))
    n))

(defun my/eat-sync-cursor ()
  "Move the shell's cursor to point when an evil insert command is used."
  (when (and (bound-and-true-p eat-terminal)
             (not eat--line-mode))
    (let* ((cursor (eat-term-display-cursor eat-terminal))
           (bounds (my/eat-input-bounds cursor))
           (bol (save-excursion (goto-char (car bounds)) (pos-bol))))
      (when (and (memq this-command '(evil-insert evil-append
                                      evil-insert-line evil-append-line))
                 (not (eat-term-in-alternative-display-p eat-terminal))
                 (<= bol (point))
                 (<= (point) (save-excursion (goto-char (cdr bounds)) (pos-eol))))
        (let ((target (max (car bounds) (min (point) (cdr bounds)))))
          (if (< target cursor)
              (eat-term-input-event
               eat-terminal (my/eat-count-chars target cursor) 'left)
            (eat-term-input-event
             eat-terminal (my/eat-count-chars cursor target) 'right))))
      ;; follow the shell's cursor again; it moves when the shell answers
      (funcall eat--synchronize-scroll-function
               (eat--synchronize-scroll-windows 'force-selected)))))

(add-hook 'eat-mode-hook
          (lambda ()
            (add-hook 'evil-insert-state-entry-hook #'my/eat-sync-cursor nil t)))

(defvar-local my/eat-side nil
  "Panel this terminal lives in: bottom or right.")
(put 'my/eat-side 'permanent-local t)

(defvar my/eat-new-side 'bottom
  "Panel for the next terminal that is started.")

(defvar my/eat-panel-height 0.3
  "Bottom panel height: a fraction of the frame (0.3) or a number of lines (15).
The resize keys update it, so the panel reopens at the size you left it.")

(defvar my/eat-panel-width 0.4
  "Right panel width: a fraction of the frame or a number of columns.")

(defun my/eat-buffer-p (buffer)
  (string-prefix-p "*eat*" (buffer-name (get-buffer buffer))))

(defun my/eat-buffers ()
  "Terminal buffers in the order they were started."
  (sort (seq-filter #'my/eat-buffer-p (buffer-list))
        (lambda (a b) (string< (buffer-name a) (buffer-name b)))))

(defun my/eat-panel-windows (&optional side)
  "Terminal windows in the SIDE panel (any panel if nil), in slot order."
  (sort (seq-filter (lambda (w)
                      (let ((ws (window-parameter w 'window-side)))
                        (and (my/eat-buffer-p (window-buffer w))
                             (memq ws '(bottom right))
                             (or (null side) (eq ws side)))))
                    (window-list))
        (lambda (a b) (< (window-parameter a 'window-slot)
                         (window-parameter b 'window-slot)))))

(defun my/eat-current-side ()
  "Panel of the selected window, or nil when it is not a terminal panel."
  (and (memq (selected-window) (my/eat-panel-windows))
       (window-parameter nil 'window-side)))

(defun my/eat-balance-panel ()
  "Give every terminal in each panel the same size."
  (dolist (side '(bottom right))
    (let ((wins (my/eat-panel-windows side)))
      (when (cdr wins)
        (balance-windows (window-parent (car wins)))))))

(defun my/eat-panel-resize (n)
  "Make the panel you are in N lines/columns bigger (negative: smaller).
Outside a terminal it resizes the bottom panel, or the right one if only it is open."
  (let* ((side (or (my/eat-current-side)
                   (and (my/eat-panel-windows 'bottom) 'bottom)
                   (and (my/eat-panel-windows 'right) 'right)))
         (win (car (my/eat-panel-windows side))))
    (cond ((not win) (message "No terminal panel is open"))
          ((eq side 'bottom)
           (window-resize win n)
           (setq my/eat-panel-height (window-total-height win)))
          (t
           (window-resize win n t)
           (setq my/eat-panel-width (window-total-width win))))))

(defun my/eat-panel-taller ()
  "Make the terminal panel you are in 5 lines/columns bigger."
  (interactive)
  (my/eat-panel-resize 5))

(defun my/eat-panel-shorter ()
  "Make the terminal panel you are in 5 lines/columns smaller."
  (interactive)
  (my/eat-panel-resize -5))

(defun my/eat-display-in-panel (buffer alist)
  "display-buffer action: show BUFFER in its panel, after the terminals there."
  (let* ((side (with-current-buffer buffer
                 (or my/eat-side (setq my/eat-side my/eat-new-side))))
         (wins (my/eat-panel-windows side))
         (slot (if wins
                   (1+ (window-parameter (car (last wins)) 'window-slot))
                 0))
         (size (if (eq side 'bottom)
                   `(window-height . ,my/eat-panel-height)
                 `(window-width . ,my/eat-panel-width)))
         (win (display-buffer-in-side-window
               buffer (append `((side . ,side) (slot . ,slot) ,size) alist))))
    (my/eat-balance-panel)
    win))

;; every *eat* buffer goes to its panel (reuse its window if already shown)
(add-to-list 'display-buffer-alist
             `(,(lambda (buf _) (my/eat-buffer-p buf))
               (display-buffer-reuse-window my/eat-display-in-panel)))

(defun my/eat-start-dir ()
  "Directory for a new terminal: the treemacs one if treemacs is open.
A hidden treemacs counts too; without one it is the current buffer's folder."
  (let ((dir (and (fboundp 'treemacs-get-local-buffer)
                  (treemacs-get-local-buffer)
                  (my/treemacs-dir))))
    (if (and dir (file-directory-p dir)) dir default-directory)))

(defun my/eat-new-in (side)
  "Start a new terminal in the SIDE panel.
Same as C-u M-x eat; C-u itself scrolls in evil normal state."
  (let ((my/eat-new-side side)
        (default-directory (my/eat-start-dir)))
    (eat nil '(4)))
  (evil-insert-state))

(defun my/eat-new ()
  "Start a new terminal in the panel you are in (bottom when not in one)."
  (interactive)
  (my/eat-new-in (or (my/eat-current-side) 'bottom)))

(defun my/eat-new-right ()
  "Start a new terminal in the right panel."
  (interactive)
  (my/eat-new-in 'right))

(defun my/eat-move ()
  "Move the current terminal to the other panel (bottom <-> right)."
  (interactive)
  (let ((side (my/eat-current-side))
        (buf (current-buffer)))
    (if (not side)
        (message "Move into a terminal in a panel first")
      (setq my/eat-side (if (eq side 'bottom) 'right 'bottom))
      (delete-window)
      (select-window (display-buffer buf))
      (evil-insert-state))))

(defun my/eat-toggle ()
  "Hide all terminal panels if any is shown; otherwise show every terminal.
Starts one if none is running.  Opening always lands in insert state."
  (interactive)
  (let ((wins (my/eat-panel-windows))
        (bufs (my/eat-buffers)))
    (cond (wins (mapc #'delete-window wins))
          (bufs (mapc #'display-buffer bufs)
                (select-window (car (my/eat-panel-windows)))
                (evil-insert-state))
          (t (let ((my/eat-new-side 'bottom)
                   (default-directory (my/eat-start-dir)))
               (eat))
             (evil-insert-state)))))

(defun my/eat-zoom ()
  "Let the current terminal fill its panel; run again to bring back the rest.
The other terminals keep running while hidden."
  (interactive)
  (let* ((side (my/eat-current-side))
         (win (selected-window))
         (wins (my/eat-panel-windows side)))
    (cond ((not side)
           (message "Move into a terminal in a panel first"))
          ((cdr wins)                     ; several shown: zoom this one
           (mapc #'delete-window (delq win wins)))
          (t                              ; zoomed: show the panel's others again, in order
           (let ((buf (current-buffer)))
             (delete-window win)
             (dolist (b (my/eat-buffers))
               (when (eq (buffer-local-value 'my/eat-side b) side)
                 (display-buffer b)))
             (select-window (get-buffer-window buf)))))
    (when (my/eat-buffer-p (current-buffer))
      (evil-insert-state))))

;; when a shell exits and its window closes, re-even the rest
(add-hook 'window-configuration-change-hook #'my/eat-balance-panel)

(evil-define-key 'normal 'global
  (kbd ", t") #'my/eat-toggle
  (kbd ", T") #'my/eat-new
  (kbd ", R") #'my/eat-new-right
  (kbd ", m") #'my/eat-move
  (kbd ", z") #'my/eat-zoom
  (kbd ", =") #'my/eat-panel-taller
  (kbd ", -") #'my/eat-panel-shorter)

;; markdown: .md files open as plain text (no markdown-mode editing view);
;; ", b" shows the rendered page on the right, refreshed on every save,
;; and ", b" again or ":q" in the preview closes it.
;; (markdown-mode stays installed only because lsp-mode requires it)
(define-derived-mode my/md-mode text-mode "MD"
  "Plain-text editing for markdown files, with a rendered preview on , b.")
(add-to-list 'auto-mode-alist '("\\.md\\'" . my/md-mode))

(defvar my/md-to-html
  "import sys;from markdown_it import MarkdownIt;sys.stdout.write(MarkdownIt('commonmark').enable(['table','strikethrough']).render(sys.stdin.read()))"
  "Python code turning markdown on stdin into HTML on stdout (markdown-it-py).")

(defvar-local my/md-preview nil "This markdown buffer's preview buffer.")
(defvar-local my/md-source nil "The markdown buffer this preview shows.")

(define-derived-mode my/md-preview-mode special-mode "MD-Preview"
  "Read-only rendered view of a markdown buffer.")

(defun my/md-render ()
  "Convert this buffer to HTML and draw it into its preview buffer."
  (require 'shr)
  (let* ((src (current-buffer))
         (dir default-directory)
         (dom (with-temp-buffer
                (insert-buffer-substring src)
                (unless (eql 0 (call-process-region (point-min) (point-max) "python3"
                                                    t t nil "-c" my/md-to-html))
                  (error "markdown to html failed: %s" (buffer-string)))
                (libxml-parse-html-region (point-min) (point-max))))
         (buf (if (buffer-live-p my/md-preview) my/md-preview
                (with-current-buffer (get-buffer-create
                                      (format "*preview %s*" (buffer-name)))
                  (my/md-preview-mode)
                  (setq my/md-source src)
                  (current-buffer))))
         ;; keep the reading position of the window showing the preview
         (win (get-buffer-window buf))
         (start (and win (window-start win)))
         (pt (with-current-buffer buf (point))))
    (setq my/md-preview buf)
    (with-current-buffer buf
      (let ((inhibit-read-only t)
            (shr-base (shr-parse-base (concat "file://" dir)))) ; relative images
        (erase-buffer)
        (shr-insert-document dom)
        (goto-char (min pt (point-max)))))
    (when win
      (set-window-start win (min start (with-current-buffer buf (point-max))))
      (set-window-point win (with-current-buffer buf (point))))
    buf))

(defun my/md-refresh ()
  "after-save-hook: re-render when the preview is open."
  (when (buffer-live-p my/md-preview)
    (my/md-render)))

(defun my/md-preview-close (src)
  "Close SRC's preview: kill its buffer and the window showing it."
  (with-current-buffer src
    (when (buffer-live-p my/md-preview)
      (dolist (w (get-buffer-window-list my/md-preview nil t))
        (unless (one-window-p) (delete-window w)))
      (kill-buffer my/md-preview))
    (setq my/md-preview nil)))

(defun my/md-preview-toggle ()
  "Open the rendered preview on the right, or close it if it is open."
  (interactive)
  (if (buffer-live-p my/md-preview)
      (my/md-preview-close (current-buffer))
    (let ((buf (my/md-render)))
      (set-window-buffer (split-window-right) buf))))

(add-hook 'my/md-mode-hook
          (lambda ()
            (add-hook 'after-save-hook #'my/md-refresh nil t)
            ;; killing the markdown buffer takes its preview with it
            (add-hook 'kill-buffer-hook
                      (lambda () (my/md-preview-close (current-buffer))) nil t)))

(evil-define-key 'normal my/md-mode-map (kbd ", b") #'my/md-preview-toggle)

;; ":q" in the preview closes it the same way ", b" does
(defun my/quit-md-preview (quit &optional force)
  "Around advice for `evil-quit'.  FORCE is the ! of :q!."
  (if (not (and (derived-mode-p 'my/md-preview-mode) (buffer-live-p my/md-source)))
      (funcall quit force)
    (let ((src my/md-source))
      (my/md-preview-close src)
      (when-let* ((w (get-buffer-window src)))
        (select-window w)))))

(advice-add 'evil-quit :around #'my/quit-md-preview)

;; eww: evil-collection binds H / L to back / forward, which hides the
;; global H / L window moves; put them back
;; (runs after evil-collection has set up eww's keys, so ours win)
(add-hook 'evil-collection-setup-hook
          (lambda (mode _keymaps)
            (when (eq mode 'eww)
              (evil-define-key '(normal motion) eww-mode-map
                (kbd "H") #'windmove-left
                (kbd "L") #'windmove-right))))
;; HTML (the preview, eww) in the editor's monospace font, not variable-pitch
(setopt shr-use-fonts nil)

(use-package au-themes
  :vc (:url "https://github.com/szymonwilczek/au-themes" :rev :newest)
  :config
  (load-theme 'au-pluvia-night t)
  ;; diff-hl bars: the theme paints them with very dark backgrounds, so use
  ;; bright colours.  Set here, after load-theme, because in neomacs (0.0.22)
  ;; the theme wins over :custom-face
  (dolist (c '((diff-hl-insert . "#4fc47f")
               (diff-hl-change . "#4aa8e8")
               (diff-hl-delete . "#f0625d")))
    (set-face-attribute (car c) nil
                        :foreground (cdr c) :background 'unspecified))
  )

;; Transparent background (text stays opaque)
(add-to-list 'default-frame-alist '(alpha-background . 75))

;; neomacs effects (0.0.23+): popups get blur.  Window animations stay off:
;; on a dark theme splits open and close with a grey flash
(defun my/blur-set (prop value)
  "Set PROP of neomacs' blur effect to VALUE, keeping its other settings."
  (customize-set-variable
   'neomacs-effect-backdrop-blur
   (plist-put (copy-sequence neomacs-effect-backdrop-blur) prop value)))

(when my/blur-p
  (neomacs-backdrop-blur-mode 1)
  (my/blur-set :radius my/blur-radius)
  ;; the default 10% white tint turns a dark theme grey
  (my/blur-set :tint-opacity 0.0)
  (my/blur-set :mode-line nil))

(defun my/blur-play ()
  "Tune the popup blur live, with a sample popup over the current buffer."
  (interactive)
  (unless my/blur-p (user-error "This Emacs has no backdrop blur"))
  (require 'posframe)
  (let ((buf " *blur-play*") (key nil))
    (unwind-protect
        (while (not (memq key '(?q ?\e)))
          (let ((fx neomacs-effect-backdrop-blur))
            (posframe-show
             buf
             :string (format "
  + / -   blur radius      %d
  ] / [   popup opacity    %d
  s / S   saturation       %.1f
  i       blur other splits  %s
  b       blur on/off      %s
  q       done
"
                             (plist-get fx :radius) my/popup-alpha
                             (plist-get fx :saturation)
                             (if (plist-get fx :inactive-windows) "on" "off")
                             (if (plist-get fx :enabled) "on" "off"))
             :poshandler #'posframe-poshandler-frame-center
             :min-width 40 :border-width 1 :border-color "gray50"
             :override-parameters (list (cons 'alpha-background my/popup-alpha)))
            ;; popups that already exist follow too
            (dolist (f (frame-list))
              (when (frame-parameter f 'parent-frame)
                (set-frame-parameter f 'alpha-background my/popup-alpha)))
            (setq key (read-key))
            (cond
             ((memq key '(?+ ?=))
              (my/blur-set :radius (min 128.0 (+ (plist-get fx :radius) 4.0))))
             ((eq key ?-)
              (my/blur-set :radius (max 1.0 (- (plist-get fx :radius) 4.0))))
             ((eq key ?\]) (setq my/popup-alpha (min 100 (+ my/popup-alpha 5))))
             ((eq key ?\[) (setq my/popup-alpha (max 0 (- my/popup-alpha 5))))
             ((eq key ?s)
              (my/blur-set :saturation (min 3.0 (+ (plist-get fx :saturation) 0.2))))
             ((eq key ?S)
              (my/blur-set :saturation (max 0.0 (- (plist-get fx :saturation) 0.2))))
             ((eq key ?i)
              (my/blur-set :inactive-windows (not (plist-get fx :inactive-windows))))
             ((eq key ?b)
              (neomacs-backdrop-blur-mode (if (plist-get fx :enabled) -1 1))))))
      (posframe-delete buf))
    ;; new popups in this session use the chosen opacity
    (setf (alist-get 'alpha-background corfu--frame-parameters) my/popup-alpha
          (alist-get 'alpha-background vertico-posframe-parameters) my/popup-alpha)
    (message "To keep: my/blur-radius %.1f, my/popup-alpha %d"
             (plist-get neomacs-effect-backdrop-blur :radius) my/popup-alpha)))

;; tells minimal-emacs.d early-init.el that init.el loaded fully
(setq minimal-emacs--success t)
