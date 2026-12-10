# src/    the book: .org pages, images, styles, fonts, plotting code
# build/  intermediate files: the .tex and its aux files
# dist/   the result: the web page with the files it uses, and the PDF
#
# The exports are org-easy-book's (Emacs package): C-c C-e B in Emacs does
# the same. EMACSFLAGS="-L dir" uses a copy of the package not installed.
EMACS ?= emacs
BOOK = $(EMACS) --batch --eval '(package-initialize)' $(EMACSFLAGS) -l org-easy-book -f

all:
	$(BOOK) org-easy-book-build

web:
	$(BOOK) org-easy-book-web

pdf:
	$(BOOK) org-easy-book-pdf

clean:
	rm -rf build dist

.PHONY: all web pdf clean
