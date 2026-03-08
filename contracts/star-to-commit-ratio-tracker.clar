;; title: star-to-commit-ratio-tracker
;; version: 1.0.0
;; summary: Tracks repositories with high star counts but minimal commits
;; description: Monitors repos with impressive documentation-to-code ratios

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-stars (err u103))
(define-constant err-invalid-commits (err u104))
(define-constant err-invalid-todo-size (err u105))
(define-constant err-invalid-codebase-size (err u106))
(define-constant min-stars u50)
(define-constant max-commits u1)

;; Data Variables
(define-data-var total-repos-tracked uint u0)
(define-data-var total-stars-collected uint u0)
(define-data-var highest-ratio uint u0)

;; Data Maps
(define-map repositories
  { repo-id: uint }
  {
    owner: principal,
    repo-name: (string-ascii 100),
    stars: uint,
    commits: uint,
    todo-size: uint,
    codebase-size: uint,
    ratio: uint,
    registered-at: uint,
    last-updated: uint
  }
)

(define-map repo-owner-index
  { owner: principal, repo-name: (string-ascii 100) }
  { repo-id: uint }
)

(define-map user-repos
  { owner: principal }
  { repo-count: uint }
)

;; Private Functions
(define-private (calculate-ratio (stars uint) (commits uint) (todo-size uint) (codebase-size uint))
  (let
    (
      (star-commit-ratio (if (is-eq commits u0) stars (/ (* stars u1000) commits)))
      (doc-code-ratio (if (is-eq codebase-size u0) todo-size (/ (* todo-size u100) codebase-size)))
    )
    (+ star-commit-ratio doc-code-ratio)
  )
)

(define-private (is-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (update-highest-ratio (new-ratio uint))
  (if (> new-ratio (var-get highest-ratio))
    (var-set highest-ratio new-ratio)
    true
  )
)

;; Public Functions
(define-public (register-repository 
  (repo-name (string-ascii 100))
  (stars uint)
  (commits uint)
  (todo-size uint)
  (codebase-size uint)
  )
  (let
    (
      (repo-id (+ (var-get total-repos-tracked) u1))
      (ratio (calculate-ratio stars commits todo-size codebase-size))
    )
    ;; Validations
    (asserts! (>= stars min-stars) err-invalid-stars)
    (asserts! (<= commits max-commits) err-invalid-commits)
    (asserts! (> todo-size u0) err-invalid-todo-size)
    (asserts! (>= codebase-size u0) err-invalid-codebase-size)
    (asserts! (is-none (map-get? repo-owner-index { owner: tx-sender, repo-name: repo-name })) 
              err-already-exists)
    
    ;; Store repository data
    (map-set repositories
      { repo-id: repo-id }
      {
        owner: tx-sender,
        repo-name: repo-name,
        stars: stars,
        commits: commits,
        todo-size: todo-size,
        codebase-size: codebase-size,
        ratio: ratio,
        registered-at: stacks-block-height,
        last-updated: stacks-block-height
      }
    )
    
    ;; Update indices
    (map-set repo-owner-index
      { owner: tx-sender, repo-name: repo-name }
      { repo-id: repo-id }
    )
    
    ;; Update user repo count
    (match (map-get? user-repos { owner: tx-sender })
      entry (map-set user-repos { owner: tx-sender } { repo-count: (+ (get repo-count entry) u1) })
      (map-set user-repos { owner: tx-sender } { repo-count: u1 })
    )
    
    ;; Update global stats
    (var-set total-repos-tracked repo-id)
    (var-set total-stars-collected (+ (var-get total-stars-collected) stars))
    (update-highest-ratio ratio)
    
    (ok repo-id)
  )
)

(define-public (update-repository-stats
  (repo-id uint)
  (stars uint)
  (commits uint)
  (todo-size uint)
  (codebase-size uint)
  )
  (let
    (
      (repo (unwrap! (map-get? repositories { repo-id: repo-id }) err-not-found))
      (new-ratio (calculate-ratio stars commits todo-size codebase-size))
    )
    ;; Ensure caller is repo owner
    (asserts! (is-eq tx-sender (get owner repo)) err-owner-only)
    
    ;; Validations
    (asserts! (>= stars min-stars) err-invalid-stars)
    (asserts! (<= commits max-commits) err-invalid-commits)
    (asserts! (> todo-size u0) err-invalid-todo-size)
    (asserts! (>= codebase-size u0) err-invalid-codebase-size)
    
    ;; Update repository
    (map-set repositories
      { repo-id: repo-id }
      (merge repo {
        stars: stars,
        commits: commits,
        todo-size: todo-size,
        codebase-size: codebase-size,
        ratio: new-ratio,
        last-updated: stacks-block-height
      })
    )
    
    ;; Update global stats
    (var-set total-stars-collected 
      (+ (- (var-get total-stars-collected) (get stars repo)) stars))
    (update-highest-ratio new-ratio)
    
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-repository (repo-id uint))
  (map-get? repositories { repo-id: repo-id })
)

(define-read-only (get-repository-by-name (owner principal) (repo-name (string-ascii 100)))
  (match (map-get? repo-owner-index { owner: owner, repo-name: repo-name })
    entry (map-get? repositories { repo-id: (get repo-id entry) })
    none
  )
)

(define-read-only (get-total-repos-tracked)
  (ok (var-get total-repos-tracked))
)

(define-read-only (get-total-stars-collected)
  (ok (var-get total-stars-collected))
)

(define-read-only (get-highest-ratio)
  (ok (var-get highest-ratio))
)

(define-read-only (get-user-repo-count (owner principal))
  (match (map-get? user-repos { owner: owner })
    entry (ok (get repo-count entry))
    (ok u0)
  )
)

(define-read-only (get-repository-ratio (repo-id uint))
  (match (map-get? repositories { repo-id: repo-id })
    repo (ok (get ratio repo))
    err-not-found
  )
)

(define-read-only (is-qualified-repo (stars uint) (commits uint))
  (and (>= stars min-stars) (<= commits max-commits))
)
