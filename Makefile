# The package's check: a new book from the skeleton, built in both formats
test:
	rm -rf build/test && mkdir -p build
	emacs --batch --eval '(package-initialize)' -L . -l org-easy-book \
	  --eval '(org-easy-book-new "build/test" "A Test Book")'
	$(MAKE) -C build/test all EMACSFLAGS="-L $(CURDIR)"
	test -s build/test/dist/a-test-book.html
	test -s build/test/dist/a-test-book.pdf
	test -s build/test/dist/book.css
	@echo "test: ok"

.PHONY: test
