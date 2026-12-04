;; runs before init.el and before packages load

;; lsp-mode parses server JSON into plists instead of hash tables (faster).
;; it's read when lsp-mode is compiled, so changing it needs a reinstall
;; of lsp-mode, lsp-ui and lsp-pyright
(setenv "LSP_USE_PLISTS" "true")

;; collect garbage only every 100MB instead of every 800KB;
;; lsp responses are large, the default means GC pauses while typing
(setq gc-cons-threshold (* 100 1024 1024))
