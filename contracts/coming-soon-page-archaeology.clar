;; title: coming-soon-page-archaeology
;; version: 1.0.0
;; summary: Archives perpetually delayed project landing pages
;; description: Preserves "launching next month" pages from 2019-2025

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-archived (err u202))
(define-constant err-invalid-year (err u203))
(define-constant err-invalid-url (err u204))
(define-constant err-invalid-delay (err u205))
(define-constant err-unauthorized (err u206))
(define-constant min-year u2019)
(define-constant max-year u2025)
(define-constant max-delay-months u72)

;; Data Variables
(define-data-var total-pages-archived uint u0)
(define-data-var total-delay-months uint u0)
(define-data-var longest-delay uint u0)
(define-data-var most-prolific-procrastinator principal contract-owner)

;; Data Maps
(define-map landing-pages
  { page-id: uint }
  {
    creator: principal,
    project-name: (string-ascii 100),
    url: (string-ascii 200),
    original-launch-date: uint,
    promised-launch-year: uint,
    promised-launch-month: uint,
    actual-status: (string-ascii 50),
    delay-months: uint,
    archived-at: uint,
    last-updated: uint,
    still-coming-soon: bool
  }
)

(define-map page-url-index
  { url: (string-ascii 200) }
  { page-id: uint }
)

(define-map creator-pages
  { creator: principal }
  { page-count: uint, total-delays: uint }
)

(define-map yearly-stats
  { year: uint }
  { page-count: uint, total-delays: uint }
)

;; Private Functions
(define-private (calculate-delay-months (promised-year uint) (promised-month uint) (archived-year uint) (archived-month uint))
  (let
    (
      (year-diff (- archived-year promised-year))
      (month-diff (if (>= archived-month promised-month)
                    (- archived-month promised-month)
                    (+ (- u12 promised-month) archived-month)))
    )
    (+ (* year-diff u12) month-diff)
  )
)

(define-private (update-longest-delay (new-delay uint))
  (if (> new-delay (var-get longest-delay))
    (var-set longest-delay new-delay)
    true
  )
)

(define-private (update-procrastinator-stats (creator principal) (delay uint))
  (let
    (
      (current-stats (default-to { page-count: u0, total-delays: u0 }
                                 (map-get? creator-pages { creator: creator })))
      (new-page-count (+ (get page-count current-stats) u1))
      (new-total-delays (+ (get total-delays current-stats) delay))
    )
    (map-set creator-pages
      { creator: creator }
      { page-count: new-page-count, total-delays: new-total-delays }
    )
    ;; Update most prolific procrastinator
    (let
      (
        (current-leader-stats (default-to { page-count: u0, total-delays: u0 }
                                           (map-get? creator-pages { creator: (var-get most-prolific-procrastinator) })))
      )
      (if (> new-page-count (get page-count current-leader-stats))
        (var-set most-prolific-procrastinator creator)
        true
      )
    )
  )
)

;; Public Functions
(define-public (archive-landing-page
  (project-name (string-ascii 100))
  (url (string-ascii 200))
  (original-launch-date uint)
  (promised-year uint)
  (promised-month uint)
  (archived-year uint)
  (archived-month uint)
  (actual-status (string-ascii 50))
  (still-coming-soon bool)
  )
  (let
    (
      (page-id (+ (var-get total-pages-archived) u1))
      (delay (calculate-delay-months promised-year promised-month archived-year archived-month))
    )
    ;; Validations
    (asserts! (>= promised-year min-year) err-invalid-year)
    (asserts! (<= promised-year max-year) err-invalid-year)
    (asserts! (and (>= promised-month u1) (<= promised-month u12)) err-invalid-year)
    (asserts! (>= archived-year promised-year) err-invalid-year)
    (asserts! (<= delay max-delay-months) err-invalid-delay)
    (asserts! (> (len url) u0) err-invalid-url)
    (asserts! (is-none (map-get? page-url-index { url: url })) err-already-archived)
    
    ;; Store landing page data
    (map-set landing-pages
      { page-id: page-id }
      {
        creator: tx-sender,
        project-name: project-name,
        url: url,
        original-launch-date: original-launch-date,
        promised-launch-year: promised-year,
        promised-launch-month: promised-month,
        actual-status: actual-status,
        delay-months: delay,
        archived-at: stacks-block-height,
        last-updated: stacks-block-height,
        still-coming-soon: still-coming-soon
      }
    )
    
    ;; Update URL index
    (map-set page-url-index { url: url } { page-id: page-id })
    
    ;; Update yearly stats
    (match (map-get? yearly-stats { year: promised-year })
      stats (map-set yearly-stats { year: promised-year }
                    { page-count: (+ (get page-count stats) u1),
                      total-delays: (+ (get total-delays stats) delay) })
      (map-set yearly-stats { year: promised-year }
              { page-count: u1, total-delays: delay })
    )
    
    ;; Update creator stats
    (update-procrastinator-stats tx-sender delay)
    
    ;; Update global stats
    (var-set total-pages-archived page-id)
    (var-set total-delay-months (+ (var-get total-delay-months) delay))
    (update-longest-delay delay)
    
    (ok page-id)
  )
)

(define-public (update-page-status
  (page-id uint)
  (actual-status (string-ascii 50))
  (still-coming-soon bool)
  )
  (let
    (
      (page (unwrap! (map-get? landing-pages { page-id: page-id }) err-not-found))
    )
    ;; Ensure caller is page creator
    (asserts! (is-eq tx-sender (get creator page)) err-unauthorized)
    
    ;; Update page status
    (map-set landing-pages
      { page-id: page-id }
      (merge page {
        actual-status: actual-status,
        still-coming-soon: still-coming-soon,
        last-updated: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (mark-as-launched (page-id uint))
  (let
    (
      (page (unwrap! (map-get? landing-pages { page-id: page-id }) err-not-found))
    )
    ;; Ensure caller is page creator
    (asserts! (is-eq tx-sender (get creator page)) err-unauthorized)
    
    ;; Update page to mark as no longer coming soon
    (map-set landing-pages
      { page-id: page-id }
      (merge page {
        actual-status: "launched",
        still-coming-soon: false,
        last-updated: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-landing-page (page-id uint))
  (map-get? landing-pages { page-id: page-id })
)

(define-read-only (get-page-by-url (url (string-ascii 200)))
  (match (map-get? page-url-index { url: url })
    entry (map-get? landing-pages { page-id: (get page-id entry) })
    none
  )
)

(define-read-only (get-total-pages-archived)
  (ok (var-get total-pages-archived))
)

(define-read-only (get-average-delay)
  (let
    (
      (total-pages (var-get total-pages-archived))
      (total-delays (var-get total-delay-months))
    )
    (if (> total-pages u0)
      (ok (/ total-delays total-pages))
      (ok u0)
    )
  )
)

(define-read-only (get-longest-delay)
  (ok (var-get longest-delay))
)

(define-read-only (get-creator-stats (creator principal))
  (ok (default-to { page-count: u0, total-delays: u0 }
                  (map-get? creator-pages { creator: creator })))
)

(define-read-only (get-yearly-stats (year uint))
  (ok (default-to { page-count: u0, total-delays: u0 }
                  (map-get? yearly-stats { year: year })))
)

(define-read-only (get-most-prolific-procrastinator)
  (ok (var-get most-prolific-procrastinator))
)

(define-read-only (is-still-coming-soon (page-id uint))
  (match (map-get? landing-pages { page-id: page-id })
    page (ok (get still-coming-soon page))
    err-not-found
  )
)

(define-read-only (calculate-procrastination-score (creator principal))
  (match (map-get? creator-pages { creator: creator })
    stats (ok (* (get page-count stats) (get total-delays stats)))
    (ok u0)
  )
)
