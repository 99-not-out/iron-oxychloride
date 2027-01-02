;;;; package.lisp -- the interface, the runtime's package, and the crate of the prompt
;;;;
;;;; There are three packages, and docs/adr/0018 says why:
;;;;
;;;;   RUST             the interface: the names that a Lisp program uses
;;;;   CLRUST.RUNTIME   what compiled Rust calls while it runs
;;;;   CLRUST.COMPILER  the compiler, the prompt, the command line and the
;;;;                    editor's entry points; it is defined in
;;;;                    src/package.lisp, and CLRUST is another name for it
;;;;
;;;; This file is the first of the system clrust/runtime, which needs nothing
;;;; of the compiler.

;;; The interface. It owns these names and nothing else: `rust:some` is
;;; RUST:SOME, whichever part defines what it names. (USE-VALUE alone is
;;; Common Lisp's own, as it always was.) Five of the names are also names of
;;; Common Lisp, for something else: a package that uses both this one and CL
;;; has to say which it means, as the two below do.
(defpackage :rust
  (:use)
  (:import-from :cl #:use-value)
  (:export
   ;; --- driver API
   #:rust                               ; macro: (rust "fn add(a: u32, b: u32) -> u32 { a + b }")
   #:load                               ; (rust:load "demo.rs")
   #:load-crate                         ; (rust:load-crate "hull/") => a package of cargo's, with what it needs
   #:run                                ; (rust:run "demo.rs")  => load, then call main
   #:eval                               ; (rust:eval "add(1, 2)") => 3
   #:expand                             ; (rust:expand "fn ...") => prints the generated Lisp
   #:parse                              ; (rust:parse "fn ...")  => the s-expression AST
   #:call                               ; (rust:call "parsed::<u8>" "12") => call what a path names
   #:value                              ; macro: (rust:value (parsed "12")) => what is in an Ok or a Some
   #:do-each                            ; (rust:do-each (x fleet) ...), as Rust's `for` goes through it
   #:repl                               ; (rust:repl)            => rust> prompt
   #:build                              ; (rust:build "demo.rs" "demo") => executable
   #:test                               ; (rust:test "tides.rs") => compile with its #[test]s, run them
   #:run-tests                          ; (rust:run-tests)       => run the #[test]s compiled so far
   #:define-rust-macro                  ; defmacro as a proc-macro system
   #:macroexpand-1                      ; (rust:macroexpand-1 "twice!(a + 1)") => what the macro writes
   #:macroexpand                        ; ... and again, while that is a macro call itself
   #:*crate-package*
   #:*overflow-checks*
   #:*cfg*                              ; what #[cfg(...)] is asked of: this machine, to begin with
   #:*args*                             ; what std::env::args() yields
   #:*debug-codegen*
   ;; --- conditions
   #:rust-panic
   #:panic-message
   #:rust-compile-error
   #:returned-error                     ; what RUST:VALUE signals for an Err
   #:returned-error-value
   ;; --- runtime values that Lisp code may want to build or take apart
   #:some #:some-p #:some-value
   #:ok #:ok-p #:ok-value
   #:err #:err-p #:err-value
   #:panic
   #:debug-string
   #:display-string
   #:locative #:loc-value
   #:make-hash-map                      ; a HashMap: a hash table under Rust's `==`
   #:make-hash-set                      ; a HashSet: one that holds each element under itself
   #:make-btree-map                     ; a BTreeMap: a row of keys in order, with their values
   #:make-btree-set                     ; a BTreeSet: such a row, with no values
   #:sorted-map-p                       ; is it either?
   #:sorted-get                         ; GETHASH for those: (sorted-get key map), and SETF of it
   #:sorted-remove                      ; REMHASH
   #:sorted-count                       ; HASH-TABLE-COUNT
   #:do-sorted                          ; (do-sorted (key value map) ...), in the order of the keys
   #:make-rc #:rc-value #:rc-strong-count ; an Rc: (make-rc value) has one owner, the caller
   #:make-ref-cell #:ref-cell-value     ; a RefCell or a Cell; a OnceLock, when something is in it
   #:lazy-value                         ; what a LazyLock holds, which is made if nothing looked before
   #:local-key-value                    ; the calling thread's own of what `thread_local!` declares
   #:drop-value                         ; what an owner does when it is done with a value
   ;; --- the restarts of a panic, for INVOKE-RESTART: see docs/beyond-rust.md
   #:use-value #:wrap #:use-index))

;;; What compiled Rust calls while it runs.
;;;
;;; THE EXPORTS ARE THE PROMISE TO COMPILED CODE. A name that compiled code
;;; uses is in this list, and what is not in it is the runtime's own
;;; business, free to change. tests/contract.lisp holds the compiler to that:
;;; it fails when the Lisp of a test program names something of the runtime's
;;; that is not here. So a new function of the runtime that the compiler is
;;; to call from compiled code is added here first.
;;;
;;; The list is in the order of the runtime's files.
(defpackage :clrust.runtime
  (:use :cl :rust)
  ;; (RUST's SOME, LOAD, EVAL, MACROEXPAND and MACROEXPAND-1, not Lisp's:
  ;; write cl:eval for Lisp's)
  (:shadowing-import-from :rust #:some #:load #:eval #:macroexpand #:macroexpand-1)
  (:export
   ;; --- runtime.lisp: panics, Option and Result, locatives, integers and floats, chars and strings, vectors
   #:+f32-infinity+ #:+f32-nan+ #:+f32-neg-infinity+ #:+f64-infinity+ #:+f64-nan+
   #:+f64-neg-infinity+ #:array-repeat #:black-box #:char-alphabetic-p #:char-alphanumeric-p
   #:char-ascii-downcase #:char-ascii-upcase #:char-control-p #:char-digit #:char-downcase-list
   #:char-escape-default #:char-escape-unicode #:char-from-digit #:char-lowercase-p
   #:char-numeric-p #:char-to-digit #:char-try-from #:char-try-into #:char-upcase-list
   #:char-uppercase-p #:checked
   #:double-float-bits #:double-float-of-bits #:expect #:expect-result #:f32/ #:f64/ #:float-acos
   #:float-acosh #:float-asin #:float-asinh #:float-atan #:float-atan2 #:float-atanh #:float-cbrt
   #:float-clamp #:float-copysign #:float-cos #:float-cosh #:float-div-euclid #:float-exp2
   #:float-expm1 #:float-exponential #:float-hypot #:float-ln #:float-log10 #:float-log1p
   #:float-log2 #:float-max #:float-midpoint #:float-min #:float-mul-add #:float-powf
   #:float-powi #:float-rem #:float-rem-euclid #:float-round #:float-signum #:float-sin
   #:float-sinh #:float-sqrt #:float-tan #:float-tanh #:float-to-int #:float-to-int-unchecked
   #:float< #:float<= #:float> #:float>= #:fmt #:int-checked-pow #:int-clamp #:int-from-bytes
   #:int-ilog10 #:int-ilog2 #:int-isqrt #:int-pow #:int-reverse-bits #:int-rotate
   #:int-saturating-pow #:int-swap-bytes #:int-to-bytes #:int-try-bool #:int-try-from #:int-try-non-zero #:int-wrapping-pow #:loc
   #:make-vec #:new-string #:option-and-then #:option-as-mut #:option-get-or-insert
   #:option-insert #:option-map #:option-replace #:option-take #:option-transpose #:parse-bool #:parse-char #:parse-float
   #:parse-int #:parse-non-zero #:program-args #:push-str #:result-transpose #:rows-join #:saturate #:slice #:slice-clone-from #:vec-clone-from #:slice-fill
   #:slice-copy-from #:slice-copy-within #:slice-of #:slice-chunk-by #:slice-split #:slice-strip
   #:vec-binary-search-by #:vec-try-reserve #:vec-dedup-by #:vec-retain-mut #:vec-split-first-mut #:vec-split-last-mut
   #:slice-repeat #:slice-rotate-left #:slice-rotate-right #:slice-split-at
   #:slice-try-into-array #:slice-try-as-array #:array-part
   #:str-bytes #:str-concat #:str-contains #:str-ends-with #:str-find
   #:str-insert #:str-len #:str-lines #:str-matches #:str-remove #:str-repeat #:str-replace
   #:str-rfind #:str-rsplit-once #:str-slice #:str-slice-mut #:str-split #:str-split-at
   #:str-split-once #:str-split-whitespace #:str-splitn #:str-starts-with #:str-strip-prefix
   #:str-strip-suffix #:str-trim #:str-trim-end #:str-trim-matches #:str-trim-start
   #:str-truncate #:string-capacity #:to-string #:to-vec #:unwrap #:unwrap-err #:unwrap-or
   #:unwrap-result #:vec #:vec-binary-search #:vec-chunks #:vec-clear #:vec-concat #:vec-dedup
   #:vec-drain #:vec-first #:vec-from #:vec-get #:vec-get-mut #:vec-insert #:vec-join #:vec-last
   #:vec-pop #:vec-push #:vec-remove #:vec-repeat #:vec-reserve #:vec-resize #:vec-set-len #:vec-sort
   #:vec-sort-by #:vec-split-first #:vec-split-last #:vec-split-off #:vec-swap #:vec-swap-remove
   #:vec-truncate #:chunks-left-over #:vec-try-into-array #:vec-windows #:vref #:whitespace-p #:with-rust-floats
   #:wrap-int #:wrap-signed
   ;; ... the arithmetic of each kind of integer, which INT-SYMBOL names:
   ;; add, subtract, multiply, divide, remainder, negate, and the two shifts
   #:i8+ #:i8- #:i8* #:i8/ #:i8-rem #:i8-neg #:i8<< #:i8>>
   #:i16+ #:i16- #:i16* #:i16/ #:i16-rem #:i16-neg #:i16<< #:i16>>
   #:i32+ #:i32- #:i32* #:i32/ #:i32-rem #:i32-neg #:i32<< #:i32>>
   #:i64+ #:i64- #:i64* #:i64/ #:i64-rem #:i64-neg #:i64<< #:i64>>
   #:i128+ #:i128- #:i128* #:i128/ #:i128-rem #:i128-neg #:i128<< #:i128>>
   #:isize+ #:isize- #:isize* #:isize/ #:isize-rem #:isize-neg #:isize<< #:isize>>
   #:u8+ #:u8- #:u8* #:u8/ #:u8-rem #:u8-neg #:u8<< #:u8>>
   #:u16+ #:u16- #:u16* #:u16/ #:u16-rem #:u16-neg #:u16<< #:u16>>
   #:u32+ #:u32- #:u32* #:u32/ #:u32-rem #:u32-neg #:u32<< #:u32>>
   #:u64+ #:u64- #:u64* #:u64/ #:u64-rem #:u64-neg #:u64<< #:u64>>
   #:u128+ #:u128- #:u128* #:u128/ #:u128-rem #:u128-neg #:u128<< #:u128>>
   #:usize+ #:usize- #:usize* #:usize/ #:usize-rem #:usize-neg #:usize<< #:usize>>
   ;; --- rt-values.lisp: what is known of each struct and enum; iterators; clone, equality and order
   #:as-iter #:lent-one-iter #:assert-eq-failed #:assert-failed #:assign-into #:unfilled #:both-ends #:char-range-iter
   #:clone-value #:copy-option #:copy-result #:copy-row #:copy-row-by #:copy-value #:do-iter #:enum-compare #:float-total-cmp #:forward-only #:iter
   #:iter-all #:iter-any #:iter-chain #:iter-cloned #:iter-cmp #:iter-collect #:iter-collect-ok
   #:iter-collect-some #:iter-collect-string #:iter-shown #:iter-count #:iter-cycle #:iter-enumerate
   #:iter-equal #:iter-exact-len #:iter-filter #:iter-filter-map #:iter-find #:iter-find-map
   #:iter-flatten #:iter-fold #:iter-fold-while #:iter-for-each #:iter-from-fn #:iter-inspect
   #:iter-last #:iter-map #:iter-map-while #:iter-max #:iter-max-by #:iter-max-by-key #:iter-min
   #:iter-min-by #:iter-min-by-key #:iter-next-back-opt #:iter-next-opt #:iter-nth
   #:iter-nth-back #:iter-partial-cmp #:iter-partition #:iter-peek-opt #:iter-peek-mut #:option-as-slice #:iter-peekable
   #:iter-position #:iter-product #:iter-reduce #:iter-repeat #:iter-rev #:iter-rfind
   #:iter-rfold #:iter-rposition #:iter-scan #:iter-skip #:iter-skip-while #:iter-step-by
   #:iter-successors #:iter-sum #:iter-take #:iter-take-while #:iter-unzip #:iter-zip
   #:lisp-value #:list-iter #:match-failed #:missing-field #:moved-out #:ordering #:ordering-of
   #:ordering-reverse #:ordering-test #:partial-ordering #:range-from-iter #:number-after #:range-iter
   #:rust-compare #:rust-equal #:rust-less #:rust-object #:str-char-indices #:iter-offset #:arguments-as-text #:decode-utf16 #:parse-failure-reason #:string-extend
   #:swap-values #:iter-size-hint #:iter-try-fold #:iter-try-for-each #:endless #:user-iter #:object-iter #:vec-extend #:vec-iter #:vec-iter-mut
   #:iter-items-left #:iter-text-left #:str-chars
   ;; --- what `==` is for a type that says so itself, and the like (docs/adr/0022): the
   ;; functions that are handed the function of the type that is held
   #:hash-tables-equal #:loc-free #:option-equal #:ref-cell-equal #:result-equal #:seq-equal
   #:sorted-maps-equal
   #:float-ordering #:known-ordering #:option-compare #:ordering-chain #:ref-cell-ordering
   #:result-compare #:seq-compare #:sorted-maps-compare
   ;; --- rt-format.lisp: {} and {:?}, and trait objects
   #:debug-float #:display-float #:dyn-box #:dyn-box-value #:dyn-impl #:dyn-receiver
   #:dyn-beside #:dyn-again #:error-source #:error-cause #:error-description #:*described* #:fmt-pad
   #:debug-begin #:debug-entries #:debug-entry #:debug-field #:debug-finish #:debug-key
   #:debug-map-entries #:debug-map-entry #:debug-value #:fmt-as #:fmt-failed #:fmt-pad-integral
   #:fmt-tried #:fmt-write #:fmt-write-arguments #:fmt-write-char #:fmt-write-str #:format-float #:format-int #:format-text #:formatter-spec
   #:number-string #:text-for-to-string
   #:make-dyn-box #:dyn-is #:dyn-downcast #:dyn-downcast-box #:dyn-type-id #:type-id-of
   #:panic-any #:resume-unwind #:set-panic-hook #:take-panic-hook #:panic-carried #:panic-with-text
   #:called-from #:calling-from #:location-column #:location-file #:location-line
   #:option-of #:define-same-place #:same-place #:undefine-same-place
   #:forget-method #:register-adt #:register-dyn-impl #:register-impl #:register-object-impl
   ;; --- rt-path.lisp: std::path and std::ffi
   #:as-fs-path #:component-normal #:component-prefix #:component-text #:component-value
   #:components-left #:fs-path-component-iter #:make-component-normal #:make-component-prefix
   #:path-separator-p #:fs-path-absolute-p #:fs-path-ancestors #:fs-path-ends-with #:fs-path-extend
   #:fs-path-extension #:fs-path-file-name #:fs-path-file-stem #:fs-path-from #:fs-path-iter
   #:fs-path-join #:fs-path-parent #:fs-path-pop #:fs-path-push #:fs-path-set-extension
   #:fs-path-set-file-name #:fs-path-starts-with #:fs-path-strip-prefix #:fs-path-text
   #:fs-path-with-extension #:fs-path-with-file-name #:iter-collect-os-string
   #:iter-collect-path #:make-fs-path #:c-text-checked #:c-text-until #:c-text-of #:c-text-made #:c-text-bytes #:c-text-not-text
   #:c-text-error-bytes #:c-text-error-position #:os-bytes #:os-from-bytes #:os-into-string #:os-len #:os-push #:os-string-extend #:os-text
   #:os-to-str #:os-to-string-lossy #:own-text
   ;; --- rt-io.lisp: std::io and std::fs
   #:fd-duplicate #:file-from-fd #:file-into-fd #:file-from-pipe #:file-type-of-p #:fs-meta-accessed #:fs-meta-blksize
   #:fs-meta-blocks #:fs-meta-changed #:fs-meta-created #:fs-meta-dev #:fs-meta-gid #:fs-meta-ino
   #:fs-meta-mode #:fs-meta-modified #:fs-meta-nlink #:fs-meta-rdev #:fs-meta-uid #:fs-meta-when
   #:fs-path-absolute #:home-dir #:join-paths #:nanos-of #:raw-fd #:seconds-of
   #:split-paths #:terminal-p #:dir-entry-ino
   #:%make-var-error-not-unicode #:buffer-reader #:byte-reader-pos #:current-dir #:cursor-inner
   #:dir-entry-name #:dir-entry-path #:env-remove-var #:env-set-var #:env-var #:error-kind
   #:file-create #:file-create-new #:file-metadata #:file-open #:file-set-len #:file-sync
   #:file-type-dir-p #:file-type-file-p #:file-type-symlink-p #:fs-canonicalize #:fs-copy
   #:fs-create-dir #:fs-create-dir-all #:fs-exists #:fs-file-type #:fs-hard-link
   #:fs-meta-file-type #:fs-meta-size #:fs-metadata #:fs-read #:fs-read-dir #:fs-read-link
   #:fs-read-to-string #:fs-remove-dir #:fs-remove-dir-all #:fs-remove-file #:fs-rename
   #:fs-symlink #:fs-symlink-metadata #:fs-write #:io-bytes #:io-copy #:io-error-custom #:io-error-downcast #:io-error-inner #:io-error-of-reserve
   #:**stdin** #:**stdout** #:**stderr** #:standard-stream-lock #:open-pipe
   #:io-error-kind #:io-error-of-kind #:io-error-raw-os-error #:io-flush #:io-lines #:io-read
   #:io-consume #:io-fill-buf #:io-read-all-text #:io-read-exact #:io-read-line #:io-read-to-end
   #:io-read-to-string #:io-read-vectored #:io-rewind #:io-seek #:io-seek-relative #:io-skip-until
   #:io-stream-position #:io-write-arguments #:io-write-vectored #:make-seek-current #:make-seek-end
   #:make-seek-start #:row-advance #:seek-current #:seek-end #:seek-start #:seek-value
   #:io-read-until #:io-split #:io-write #:io-write-all #:io-write-fmt #:lend #:make-byte-reader
   #:make-cursor #:make-open-options #:open-options-append #:open-options-create
   #:open-options-create-new #:open-options-open #:open-options-read #:open-options-truncate
   #:open-options-write #:os-error #:path-exists-p #:path-type-p #:reader-inner #:str-from-utf8
   #:limited-from #:limited-limit #:limited-set-limit #:make-limited
   #:string-from-utf8 #:string-from-utf8-lossy #:temp-dir #:utf8-error-bytes
   #:utf8-error-error-len #:utf8-error-valid-up-to #:var-error #:var-error-not-unicode
   #:var-error-not-unicode-0
   ;; --- rt-collections.lisp: VecDeque, LinkedList, BinaryHeap, and the rows that BTreeMap and BTreeSet are
   #:deque-insert #:deque-range #:deque-range-mut #:deque-ref #:deque-remove #:deque-rotate-left
   #:deque-rotate-right #:deque-split-off #:deque-swap #:deque-swap-remove-back
   #:deque-swap-remove-front #:heap-append #:heap-drain #:heap-extend #:heap-from
   #:heap-into-sorted-vec #:heap-pop #:heap-push #:heap-retain #:iter-collect-sorted-map
   #:iter-collect-sorted-set #:linked-list-split-off #:queue-pop-front #:sorted-end-entry
   #:sorted-map #:sorted-pop #:sorted-range #:sorted-split-off
   ;; --- rt-ranges.lisp: a range that is a value
   #:range-inclusive-iter #:range-inclusive-nth #:range-value-bounds #:range-value-iter
   #:slice-by-range #:part-by-range #:slice-by-bounds #:part-by-bounds #:range-value-from-iter #:range-value-keys #:index-bounds #:str-replace-range #:str-drain #:str-extend-within
   #:str-match-indices #:char-boundary #:str-rsplit #:str-split-terminator #:str-split-inclusive
   #:str-split-ascii-whitespace #:str-trim-ascii #:str-split-at-mut #:str-utf16
   #:string-from-utf16 #:char-encode #:char-escape-debug #:write-range-debug
   ;; --- rt-hash.lisp: DefaultHasher, and what the `hash` of a type feeds one
   #:copy-default-hasher #:hash-into #:hash-items #:hash-option #:hash-ordering #:hash-result #:hash-seq #:hash-sorted-map
   #:hasher-feed #:hasher-finish #:hasher-write-bytes #:hasher-write-duration #:hasher-write-int
   #:hasher-write-os-str #:hasher-write-str #:hasher-write-wide #:build-hasher-default #:make-default-hasher #:table-builder
   ;; --- rt-hash.lisp: HashMap, HashSet, BTreeMap and BTreeSet
   #:entry-and-modify #:entry-key #:entry-or-insert #:entry-or-insert-with #:hash-map-clear
   #:hash-map-contains-key #:hash-map-drain #:hash-map-extend #:hash-map-get
   #:lent-key #:lending-equal #:lending-hash #:lending-order
   #:hash-map-get-key-value #:hash-map-get-mut #:hash-map-index #:hash-map-insert #:hash-map-iter
   #:hash-map-iter-mut #:hash-map-keys #:hash-map-remove #:hash-map-remove-entry
   #:hash-map-retain #:hash-map-values #:hash-map-values-mut #:hash-set-difference
   #:hash-set-disjoint-p #:hash-set-drain #:hash-set-extend #:hash-set-insert
   #:hash-set-intersection #:hash-set-remove #:hash-set-replace #:hash-set-retain
   #:hash-set-subset-p #:hash-set-symmetric-difference #:hash-set-take #:hash-set-union
   #:iter-collect-map #:iter-collect-set #:make-map-entry #:map-entry #:map-entry-key
   #:current-exe #:env-var-os #:env-vars #:make-nothing-to-read #:make-repeating #:process-abort #:set-current-dir
   #:table-capacity #:table-extract-if #:table-get-disjoint
   #:slice-array-windows #:slice-as-chunks #:slice-first-chunk #:slice-last-chunk #:slice-whole
   #:rows-flattened #:vec-extract-if #:vec-splice #:rc-new-cyclic #:heap-peek-mut #:peek-mut
   #:peek-mut-pop
   #:entry-fill #:entry-insert-entry #:entry-occupied #:entry-record #:entry-remove
   #:entry-remove-entry #:entry-replace #:entry-vacant #:entry-value #:entry-value-there
   #:make-entry-occupied #:make-entry-vacant #:sorted-end-occupied
   #:occupied-entry #:ordered-occupied-entry #:ordered-vacant-entry #:vacant-entry #:write-entry-debug
   #:table-append #:table-entries #:table-keys
   ;; --- rt-rc.lisp: Rc, Arc and Weak, RefCell and Cell, and what it is to drop a value
   #:call-borrowing #:call-borrowing-mut #:cell-borrow #:cell-borrow-mut #:cell-try-borrow
   #:cell-try-borrow-mut #:clone-as #:drop-all #:drop-as #:dropping-unless #:guard-value
   #:cell-guard-cell #:guard-part #:guard-part-if #:guard-part-mut #:guard-part-mut-if #:guard-parts
   #:guard-parts-mut #:discriminant #:manually-drop #:maybe-uninit #:non-zero #:pin #:unsafe-cell
   #:hash-map-clear-dropping #:hash-map-insert-dropping #:hash-map-remove-dropping
   #:hash-set-insert-dropping #:hash-set-remove-dropping #:held-error-value #:make-lock-cell
   #:cow-add #:cow-borrowed #:cow-borrowed-p #:cow-clone #:cow-owned #:cow-owned-p #:cow-value
   #:iter-behind-cows #:make-cow-borrowed #:make-cow-owned #:runtime-record #:shown-as #:shown-as-cow #:write-cow-debug
   #:shown-as-first #:write-first-debug
   #:key-pointee #:make-weak-ref #:note-temp #:owning-closure #:owns-p #:rc-cell #:rc-cell-strong #:rc-cell-value
   #:rc-cell-weak #:rc-as-object #:rc-of-object #:shared-impl #:rc-clone #:rc-downgrade #:rc-get-mut #:rc-into-inner #:rc-make-mut
   #:rc-try-unwrap #:rc-unwrap-or-clone #:ref-cell #:ref-cell-replace #:ref-cell-swap
   #:take-if-owning #:unwrap-or-dropping #:vec-clear-dropping #:vec-dedup-dropping
   #:vec-truncate-dropping #:weak-clone #:weak-ptr-eq #:weak-strong-count #:weak-upgrade
   #:weak-weak-count
   ;; --- rt-pointers.lisp: `*const T` and `*mut T`
   #:bare-pointer #:element-pointer #:hash-pointer #:initialized #:kept-pointer #:loc-pointer #:no-zeroed-value #:not-initialized #:null-pointer
   #:array-at #:array-pointer-to #:array-start
   #:numbers-seen-as #:object-pointer #:place-pointer #:pointed #:pointer #:pointer-add
   #:pointer-address #:pointer-compare #:pointer-copy #:pointer-distance #:pointer-equal
   #:pointer-fill #:pointer-loc #:some-address
   #:vec-of-pointer #:vec-spare #:pointer-ref-to-change #:pointer-seen-as #:raw-decode #:raw-encode #:no-such-view
   #:pointer-null-p #:pointer-put #:pointer-ref #:pointer-replace #:pointer-row #:pointer-same-p
   #:pointer-string #:pointer-swap #:pointer-take #:rc-of-pointer #:row-start #:slice-pointer
   #:slice-pointer-row #:slice-seen-as #:text-start #:value-pointer #:write-non-null-debug
   ;; --- rt-threads.lisp: std::thread, channels and thread-locals
   #:call-with-thread-scope #:catch-unwind #:current-thread #:join-handle #:join-handle-thread
   #:local-key #:local-key-set #:local-key-try #:make-local-key #:make-thread-builder #:rust-thread-id
   #:rust-thread-name #:scope-spawn #:thread-builder-named #:thread-builder-spawn
   #:thread-finished-p #:thread-join #:thread-panicking #:thread-park #:thread-spawn
   #:thread-parallelism #:thread-unpark #:thread-yield
   ;; --- rt-sync.lisp: std::sync: Mutex, RwLock, Condvar, Barrier, the atomics
   #:atomic #:atomic-change #:atomic-compare-exchange #:atomic-fetch-update #:atomic-load
   #:atomic-pointer-exchange #:atomic-ptr
   #:atomic-ordering #:atomic-store #:atomic-swap #:atomic-value #:barrier-wait #:channel-pair
   #:channel-send #:condvar-notify #:condvar-wait #:condvar-wait-timeout #:condvar-wait-while
   #:lock-clear-poison #:lock-into-inner #:lock-poisoned-p #:lock-result #:lock-try #:make-atomic
   #:make-barrier #:make-condvar #:mutex-lock #:poison-error #:receiver #:receiver-iter
   #:receiver-recv #:receiver-recv-timeout #:receiver-try-recv #:recv-timeout-error
   #:rw-lock-read #:send-error #:sender #:sender-clone #:try-recv-error #:try-send-error
   ;; --- rt-time.lisp: std::time
   #:duration #:duration-add #:duration-as-secs-f32 #:duration-as-secs-f64 #:duration-checked-add
   #:duration-checked-div #:duration-checked-mul #:duration-checked-sub #:duration-div
   #:duration-div-f32 #:duration-div-f64 #:duration-from-float #:duration-mul #:duration-mul-f32
   #:duration-mul-f64 #:duration-new #:duration-saturating-mul #:duration-try-from-float
   #:duration-saturating-add #:duration-saturating-sub #:duration-sub #:duration-sum
   #:duration-times #:instant #:instant-add #:instant-checked-add #:instant-checked-since
   #:instant-checked-sub #:instant-elapsed #:instant-now #:instant-since #:instant-sub
   #:system-time-elapsed #:system-time-now #:system-time-since #:thread-sleep
   ;; --- rt-once.lisp: OnceLock and OnceCell, LazyLock and LazyCell
   #:lazy-lock #:make-lazy #:make-once #:make-once-cell #:once-call #:once-cell
   #:once-clone #:once-completed-p #:once-equal #:once-get #:once-get-mut #:once-get-or-init #:once-lock #:once-set
   #:once-take
   ;; --- rt-futures.lisp: std::task
   #:make-waker #:waker #:waker-noop #:waker-wake-up #:waker-wake-up-by-ref #:waker-will-wake
   ;; --- rt-async.lisp: what an `async` block is
   #:async-block #:async-block-resume #:async-block-take #:async-lambda #:await #:await-poll
   #:make-async-block #:task-context #:async-block-gives
   ;; --- rt-process.lisp: std::process and std::env
   #:%make-process-child #:%make-process-output #:child-id #:child-kill #:child-stderr
   #:child-stdin #:child-stdout #:child-try-wait #:child-wait #:child-wait-with-output #:command
   #:command-arg #:command-args-from #:command-args-told #:command-envs-told #:command-dir-told
   #:command-dir #:command-env-clear #:command-envs-from
   #:command-output #:command-program #:command-set-env #:command-spawn #:command-status
   #:command-stderr #:command-stdin #:command-stdout #:exit-status-code #:new-command
   #:output-status #:output-stderr #:output-stdout #:process-child #:process-exit
   #:process-output
   ;; --- rt-net.lisp: std::net
   #:hash-address #:host-socket-addrs #:ip-addr #:ip-addr-v4 #:ip-addr-v4-0 #:ip-addr-v6 #:ip-addr-v6-0
   #:ip-from-octets #:ip-from-segments #:ip-from-str #:ipv4-from-octets #:ipv4-from-str #:ipv4-octets
   #:ipv6-from-octets #:ipv6-from-segments #:ipv6-from-str #:ipv6-octets #:ipv6-segments
   #:make-ip-addr-v4 #:make-ip-addr-v6 #:make-socket-addr-v4 #:make-socket-addr-v6
   #:socket-addr #:socket-addr-from-str #:socket-addr-new #:socket-addr-v4 #:socket-addr-v4-0
   #:socket-addr-v6 #:socket-addr-v6-0 #:socket-v4-from-str #:socket-v4-ip #:socket-v4-new
   #:socket-v4-port #:socket-v6-flow-info #:socket-v6-from-str #:socket-v6-ip #:socket-v6-new
   #:socket-v6-port #:socket-v6-scope-id #:tcp-accept #:tcp-bind #:tcp-connect #:tcp-connect-timeout
   #:tcp-incoming #:tcp-local-addr #:tcp-nodelay #:tcp-peek #:tcp-peer-addr #:tcp-read-timeout
   #:tcp-set-nodelay #:tcp-set-nonblocking #:tcp-set-read-timeout #:tcp-set-ttl
   #:tcp-set-write-timeout #:tcp-shutdown #:tcp-take-error #:tcp-try-clone #:tcp-ttl
   #:tcp-write-timeout #:text-socket-addrs
   ;; --- rt-test.lisp: the functions that #[test] marks
   #:register-test
   ;; --- what compiled code holds as data, and the runtime knows by its name:
   ;; the types of the library, as they are written in a type that is handed
   ;; to DEBUG-STRING or to DROP-AS: (:std hash-map :string :u32)
   #:arc #:binary-heap #:btree-map #:btree-set #:buf-reader #:buf-writer #:cell #:cell-mut
   #:cell-ref #:cursor #:hash-map #:hash-set #:lazy-cell #:linked-list #:mutex #:mutex-guard #:rc
   #:rw-lock #:rw-read-guard #:rw-write-guard #:scoped-join-handle #:sync-sender #:sync-weak
   #:take #:try-lock-error #:vec-deque #:weak
   ;; ... what stands where a value was moved out, and what is in a OnceLock
   ;; that nothing has filled, which a Lisp program may meet; and the two
   ;; properties of a struct's name that say how its values are cloned and dropped
   #:%moved #:%unset #:clone-plan #:drop-plan))

;;; The default "crate": where Rust definitions land unless told otherwise.
;;; It uses CL so that a Lisp programmer can (in-package :rust-user) and call
;;; Rust functions unqualified, and so that lisp!("...") reads naturally.
(defpackage :rust-user
  (:use :cl))
