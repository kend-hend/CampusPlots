;; CampusPlots - Virtual classrooms and lecture halls for online learning institutions
;; Manages campus plots (rooms/halls), enrollment, sessions, and access control

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-PLOT-NOT-FOUND        (err u101))
(define-constant ERR-PLOT-ALREADY-EXISTS   (err u102))
(define-constant ERR-ALREADY-ENROLLED      (err u103))
(define-constant ERR-NOT-ENROLLED          (err u104))
(define-constant ERR-PLOT-FULL             (err u105))
(define-constant ERR-SESSION-NOT-FOUND     (err u106))
(define-constant ERR-SESSION-ACTIVE        (err u107))
(define-constant ERR-SESSION-NOT-ACTIVE    (err u108))
(define-constant ERR-INVALID-PARAM         (err u109))
(define-constant ERR-INSUFFICIENT-FUNDS    (err u110))
(define-constant ERR-PLOT-INACTIVE         (err u111))
(define-constant ERR-NOT-INSTRUCTOR        (err u112))
(define-constant ERR-ALREADY-INSTRUCTOR    (err u113))
(define-constant ERR-SESSION-ENDED         (err u114))
(define-constant ERR-TRANSFER-FAILED       (err u115))

;; Plot types
(define-constant PLOT-TYPE-CLASSROOM    u1)
(define-constant PLOT-TYPE-LECTURE-HALL u2)
(define-constant PLOT-TYPE-LAB         u3)
(define-constant PLOT-TYPE-SEMINAR     u4)

;; Session states
(define-constant SESSION-STATE-SCHEDULED u0)
(define-constant SESSION-STATE-ACTIVE    u1)
(define-constant SESSION-STATE-ENDED     u2)

;; Enrollment roles
(define-constant ROLE-STUDENT    u1)
(define-constant ROLE-INSTRUCTOR u2)
(define-constant ROLE-AUDITOR    u3)

;; Pricing tiers (in micro-STX)
(define-constant TIER-FREE       u0)
(define-constant TIER-BASIC      u1000000)   ;; 1 STX
(define-constant TIER-STANDARD   u5000000)   ;; 5 STX
(define-constant TIER-PREMIUM    u10000000)  ;; 10 STX

;; Max values
(define-constant MAX-CAPACITY        u500)
(define-constant MAX-NAME-LEN        u64)
(define-constant MAX-DESC-LEN        u256)
(define-constant MAX-SESSIONS        u1000)
(define-constant PLATFORM-FEE-BPS   u250)    ;; 2.5% in basis points

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var next-plot-id    uint u1)
(define-data-var next-session-id uint u1)
(define-data-var platform-wallet principal CONTRACT-OWNER)
(define-data-var total-plots     uint u0)
(define-data-var total-sessions  uint u0)
(define-data-var total-revenue   uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Core plot (classroom/lecture hall) record
(define-map plots
  { plot-id: uint }
  {
    owner:        principal,
    name:         (string-ascii 64),
    description:  (string-ascii 256),
    plot-type:    uint,
    capacity:     uint,
    enrolled:     uint,
    price:        uint,         ;; enrollment fee in micro-STX
    is-active:    bool,
    created-at:   uint,
    updated-at:   uint,
    session-count: uint,
    total-earned: uint
  }
)

;; Index: owner -> list of owned plot ids (up to 50 plots per owner)
(define-map owner-plots
  { owner: principal }
  { plot-ids: (list 50 uint) }
)

;; Enrollment record per (plot, student)
(define-map enrollments
  { plot-id: uint, student: principal }
  {
    role:        uint,
    enrolled-at: uint,
    sessions-attended: uint,
    is-active:   bool,
    paid:        uint    ;; amount paid to enroll
  }
)

;; Session record
(define-map sessions
  { session-id: uint }
  {
    plot-id:      uint,
    instructor:   principal,
    title:        (string-ascii 64),
    description:  (string-ascii 256),
    state:        uint,
    started-at:   uint,
    ended-at:     uint,
    duration:     uint,    ;; planned duration in blocks
    attendees:    uint,
    max-attendees: uint
  }
)

;; Attendance record per (session, attendee)
(define-map attendance
  { session-id: uint, attendee: principal }
  {
    joined-at:  uint,
    left-at:    uint,
    is-present: bool
  }
)

;; Instructor permissions per plot
(define-map plot-instructors
  { plot-id: uint, instructor: principal }
  { approved: bool, added-at: uint }
)

;; Ratings: student rates a session (1-5)
(define-map session-ratings
  { session-id: uint, rater: principal }
  { rating: uint, rated-at: uint }
)

;; Aggregate session rating info
(define-map session-rating-totals
  { session-id: uint }
  { total-score: uint, count: uint }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-plot-owner (plot-id uint))
  (match (map-get? plots { plot-id: plot-id })
    plot (is-eq tx-sender (get owner plot))
    false
  )
)

(define-private (is-plot-instructor (plot-id uint) (user principal))
  (match (map-get? plot-instructors { plot-id: plot-id, instructor: user })
    record (get approved record)
    false
  )
)

(define-private (is-enrolled (plot-id uint) (user principal))
  (match (map-get? enrollments { plot-id: plot-id, student: user })
    record (get is-active record)
    false
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) u10000)
)

(define-private (valid-plot-type (pt uint))
  (or (is-eq pt PLOT-TYPE-CLASSROOM)
      (or (is-eq pt PLOT-TYPE-LECTURE-HALL)
          (or (is-eq pt PLOT-TYPE-LAB)
              (is-eq pt PLOT-TYPE-SEMINAR))))
)

(define-private (valid-role (role uint))
  (or (is-eq role ROLE-STUDENT)
      (or (is-eq role ROLE-INSTRUCTOR)
          (is-eq role ROLE-AUDITOR)))
)

(define-private (append-plot-id (existing (list 50 uint)) (new-id uint))
  (unwrap-panic (as-max-len? (append existing new-id) u50))
)

;; ============================================================
;; Plot Management
;; ============================================================

;; Create a new campus plot (classroom, lecture hall, lab, seminar room)
(define-public (create-plot
    (name        (string-ascii 64))
    (description (string-ascii 256))
    (plot-type   uint)
    (capacity    uint)
    (price       uint))
  (let
    (
      (plot-id (var-get next-plot-id))
      (current-plots (default-to { plot-ids: (list) }
                       (map-get? owner-plots { owner: tx-sender })))
    )
    (asserts! (valid-plot-type plot-type) ERR-INVALID-PARAM)
    (asserts! (and (> capacity u0) (<= capacity MAX-CAPACITY)) ERR-INVALID-PARAM)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)

    (map-set plots
      { plot-id: plot-id }
      {
        owner:         tx-sender,
        name:          name,
        description:   description,
        plot-type:     plot-type,
        capacity:      capacity,
        enrolled:      u0,
        price:         price,
        is-active:     true,
        created-at:    stacks-block-height,
        updated-at:    stacks-block-height,
        session-count: u0,
        total-earned:  u0
      }
    )

    ;; Register the plot owner as an instructor automatically
    (map-set plot-instructors
      { plot-id: plot-id, instructor: tx-sender }
      { approved: true, added-at: stacks-block-height }
    )

    ;; Track owner -> plot relationship
    (map-set owner-plots
      { owner: tx-sender }
      { plot-ids: (append-plot-id (get plot-ids current-plots) plot-id) }
    )

    (var-set next-plot-id (+ plot-id u1))
    (var-set total-plots (+ (var-get total-plots) u1))

    (ok plot-id)
  )
)

;; Update plot metadata (owner only)
(define-public (update-plot
    (plot-id     uint)
    (name        (string-ascii 64))
    (description (string-ascii 256))
    (capacity    uint)
    (price       uint)
    (is-active   bool))
  (let ((plot (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner plot)) ERR-NOT-AUTHORIZED)
    (asserts! (and (> capacity u0) (<= capacity MAX-CAPACITY)) ERR-INVALID-PARAM)
    (asserts! (>= capacity (get enrolled plot)) ERR-INVALID-PARAM)
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)

    (map-set plots
      { plot-id: plot-id }
      (merge plot {
        name:       name,
        description: description,
        capacity:   capacity,
        price:      price,
        is-active:  is-active,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Deactivate a plot (owner only)
(define-public (deactivate-plot (plot-id uint))
  (let ((plot (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner plot)) ERR-NOT-AUTHORIZED)
    (map-set plots
      { plot-id: plot-id }
      (merge plot { is-active: false, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Transfer ownership of a plot
(define-public (transfer-plot (plot-id uint) (new-owner principal))
  (let ((plot (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner plot)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq new-owner tx-sender)) ERR-INVALID-PARAM)

    (map-set plots
      { plot-id: plot-id }
      (merge plot { owner: new-owner, updated-at: stacks-block-height })
    )

    ;; Grant instructor access to new owner
    (map-set plot-instructors
      { plot-id: plot-id, instructor: new-owner }
      { approved: true, added-at: stacks-block-height }
    )

    (ok true)
  )
)

;; ============================================================
;; Instructor Management
;; ============================================================

;; Add an instructor to a plot (plot owner only)
(define-public (add-instructor (plot-id uint) (instructor principal))
  (let ((plot (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner plot)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-plot-instructor plot-id instructor)) ERR-ALREADY-INSTRUCTOR)

    (map-set plot-instructors
      { plot-id: plot-id, instructor: instructor }
      { approved: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Remove an instructor from a plot (plot owner only)
(define-public (remove-instructor (plot-id uint) (instructor principal))
  (let ((plot (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner plot)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq instructor (get owner plot))) ERR-NOT-AUTHORIZED)
    (asserts! (is-plot-instructor plot-id instructor) ERR-NOT-INSTRUCTOR)

    (map-set plot-instructors
      { plot-id: plot-id, instructor: instructor }
      { approved: false, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; ============================================================
;; Enrollment
;; ============================================================

;; Enroll in a campus plot (pay the enrollment fee if any)
(define-public (enroll (plot-id uint) (role uint))
  (let
    (
      (plot (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND))
      (fee  (get price plot))
    )
    (asserts! (get is-active plot) ERR-PLOT-INACTIVE)
    (asserts! (valid-role role) ERR-INVALID-PARAM)
    (asserts! (not (is-enrolled plot-id tx-sender)) ERR-ALREADY-ENROLLED)
    (asserts! (< (get enrolled plot) (get capacity plot)) ERR-PLOT-FULL)

    ;; Collect enrollment fee if non-zero
    (if (> fee u0)
      (let
        (
          (platform-fee (calculate-platform-fee fee))
          (owner-share  (- fee (calculate-platform-fee fee)))
        )
        (try! (stx-transfer? platform-fee tx-sender (var-get platform-wallet)))
        (try! (stx-transfer? owner-share  tx-sender (get owner plot)))
        (map-set plots { plot-id: plot-id }
          (merge plot {
            total-earned: (+ (get total-earned plot) owner-share),
            updated-at:   stacks-block-height
          })
        )
        (var-set total-revenue (+ (var-get total-revenue) fee))
      )
      true
    )

    ;; Record enrollment
    (map-set enrollments
      { plot-id: plot-id, student: tx-sender }
      {
        role:              role,
        enrolled-at:       stacks-block-height,
        sessions-attended: u0,
        is-active:         true,
        paid:              fee
      }
    )

    ;; Increment enrolled count
    (map-set plots { plot-id: plot-id }
      (merge plot {
        enrolled:   (+ (get enrolled plot) u1),
        updated-at: stacks-block-height
      })
    )

    (ok true)
  )
)

;; Unenroll from a campus plot
(define-public (unenroll (plot-id uint))
  (let
    (
      (plot       (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND))
      (enrollment (unwrap! (map-get? enrollments { plot-id: plot-id, student: tx-sender })
                           ERR-NOT-ENROLLED))
    )
    (asserts! (get is-active enrollment) ERR-NOT-ENROLLED)

    (map-set enrollments
      { plot-id: plot-id, student: tx-sender }
      (merge enrollment { is-active: false })
    )

    (map-set plots { plot-id: plot-id }
      (merge plot {
        enrolled:   (if (> (get enrolled plot) u0)
                      (- (get enrolled plot) u1)
                      u0),
        updated-at: stacks-block-height
      })
    )

    (ok true)
  )
)

;; Plot owner can remove a student
(define-public (remove-student (plot-id uint) (student principal))
  (let
    (
      (plot       (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND))
      (enrollment (unwrap! (map-get? enrollments { plot-id: plot-id, student: student })
                           ERR-NOT-ENROLLED))
    )
    (asserts! (is-eq tx-sender (get owner plot)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active enrollment) ERR-NOT-ENROLLED)

    (map-set enrollments
      { plot-id: plot-id, student: student }
      (merge enrollment { is-active: false })
    )

    (map-set plots { plot-id: plot-id }
      (merge plot {
        enrolled:   (if (> (get enrolled plot) u0)
                      (- (get enrolled plot) u1)
                      u0),
        updated-at: stacks-block-height
      })
    )

    (ok true)
  )
)

;; ============================================================
;; Session Management
;; ============================================================

;; Schedule a new session in a plot (instructor or owner)
(define-public (schedule-session
    (plot-id       uint)
    (title         (string-ascii 64))
    (description   (string-ascii 256))
    (duration      uint)
    (max-attendees uint))
  (let
    (
      (plot       (unwrap! (map-get? plots { plot-id: plot-id }) ERR-PLOT-NOT-FOUND))
      (session-id (var-get next-session-id))
      (cap        (if (< max-attendees (get capacity plot))
                    max-attendees
                    (get capacity plot)))
    )
    (asserts! (get is-active plot) ERR-PLOT-INACTIVE)
    (asserts! (or (is-eq tx-sender (get owner plot))
                  (is-plot-instructor plot-id tx-sender))
              ERR-NOT-AUTHORIZED)
    (asserts! (> duration u0) ERR-INVALID-PARAM)
    (asserts! (> (len title) u0) ERR-INVALID-PARAM)
    (asserts! (> max-attendees u0) ERR-INVALID-PARAM)

    (map-set sessions
      { session-id: session-id }
      {
        plot-id:       plot-id,
        instructor:    tx-sender,
        title:         title,
        description:   description,
        state:         SESSION-STATE-SCHEDULED,
        started-at:    u0,
        ended-at:      u0,
        duration:      duration,
        attendees:     u0,
        max-attendees: cap
      }
    )

    ;; Bump session count on the plot
    (map-set plots { plot-id: plot-id }
      (merge plot {
        session-count: (+ (get session-count plot) u1),
        updated-at:    stacks-block-height
      })
    )

    (var-set next-session-id (+ session-id u1))
    (var-set total-sessions  (+ (var-get total-sessions) u1))

    (ok session-id)
  )
)

;; Start a scheduled session
(define-public (start-session (session-id uint))
  (let ((session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender (get instructor session))
                  (is-plot-owner (get plot-id session)))
              ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state session) SESSION-STATE-SCHEDULED) ERR-SESSION-ACTIVE)

    (map-set sessions
      { session-id: session-id }
      (merge session {
        state:      SESSION-STATE-ACTIVE,
        started-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; End an active session
(define-public (end-session (session-id uint))
  (let ((session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender (get instructor session))
                  (is-plot-owner (get plot-id session)))
              ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state session) SESSION-STATE-ACTIVE) ERR-SESSION-NOT-ACTIVE)

    (map-set sessions
      { session-id: session-id }
      (merge session {
        state:    SESSION-STATE-ENDED,
        ended-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Join an active session (must be enrolled in the plot)
(define-public (join-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND))
      (plot-id (get plot-id session))
    )
    (asserts! (is-eq (get state session) SESSION-STATE-ACTIVE) ERR-SESSION-NOT-ACTIVE)
    (asserts! (is-enrolled plot-id tx-sender) ERR-NOT-ENROLLED)
    (asserts! (< (get attendees session) (get max-attendees session)) ERR-PLOT-FULL)
    (asserts!
      (match (map-get? attendance { session-id: session-id, attendee: tx-sender })
        rec (not (get is-present rec))
        true
      )
      ERR-ALREADY-ENROLLED
    )

    (map-set attendance
      { session-id: session-id, attendee: tx-sender }
      {
        joined-at:  stacks-block-height,
        left-at:    u0,
        is-present: true
      }
    )

    (map-set sessions
      { session-id: session-id }
      (merge session { attendees: (+ (get attendees session) u1) })
    )

    ;; Increment sessions-attended on the enrollment record
    (match (map-get? enrollments { plot-id: plot-id, student: tx-sender })
      enrollment
        (map-set enrollments
          { plot-id: plot-id, student: tx-sender }
          (merge enrollment {
            sessions-attended: (+ (get sessions-attended enrollment) u1)
          })
        )
      true
    )

    (ok true)
  )
)

;; Leave an active session
(define-public (leave-session (session-id uint))
  (let
    (
      (session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND))
      (record  (unwrap! (map-get? attendance { session-id: session-id, attendee: tx-sender })
                        ERR-NOT-ENROLLED))
    )
    (asserts! (get is-present record) ERR-NOT-ENROLLED)

    (map-set attendance
      { session-id: session-id, attendee: tx-sender }
      (merge record { is-present: false, left-at: stacks-block-height })
    )

    (map-set sessions
      { session-id: session-id }
      (merge session {
        attendees: (if (> (get attendees session) u0)
                    (- (get attendees session) u1)
                    u0)
      })
    )

    (ok true)
  )
)

;; ============================================================
;; Ratings
;; ============================================================

;; Rate an ended session (1-5 stars, enrolled students only, one rating per user)
(define-public (rate-session (session-id uint) (rating uint))
  (let
    (
      (session (unwrap! (map-get? sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND))
      (current (default-to { total-score: u0, count: u0 }
                 (map-get? session-rating-totals { session-id: session-id })))
    )
    (asserts! (is-eq (get state session) SESSION-STATE-ENDED) ERR-SESSION-NOT-ACTIVE)
    (asserts! (is-enrolled (get plot-id session) tx-sender) ERR-NOT-ENROLLED)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-PARAM)
    (asserts!
      (is-none (map-get? session-ratings { session-id: session-id, rater: tx-sender }))
      ERR-ALREADY-ENROLLED
    )

    (map-set session-ratings
      { session-id: session-id, rater: tx-sender }
      { rating: rating, rated-at: stacks-block-height }
    )

    (map-set session-rating-totals
      { session-id: session-id }
      {
        total-score: (+ (get total-score current) rating),
        count:       (+ (get count current) u1)
      }
    )

    (ok true)
  )
)

;; ============================================================
;; Platform Administration
;; ============================================================

;; Update the platform wallet address (contract owner only)
(define-public (set-platform-wallet (new-wallet principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set platform-wallet new-wallet)
    (ok true)
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

;; Get plot details
(define-read-only (get-plot (plot-id uint))
  (map-get? plots { plot-id: plot-id })
)

;; Get session details
(define-read-only (get-session (session-id uint))
  (map-get? sessions { session-id: session-id })
)

;; Get enrollment details for a student in a plot
(define-read-only (get-enrollment (plot-id uint) (student principal))
  (map-get? enrollments { plot-id: plot-id, student: student })
)

;; Check if a user is enrolled in a plot
(define-read-only (check-enrollment (plot-id uint) (user principal))
  (is-enrolled plot-id user)
)

;; Check if a user is an approved instructor on a plot
(define-read-only (check-instructor (plot-id uint) (user principal))
  (is-plot-instructor plot-id user)
)

;; Get attendance record for a user in a session
(define-read-only (get-attendance (session-id uint) (attendee principal))
  (map-get? attendance { session-id: session-id, attendee: attendee })
)

;; Get session rating totals
(define-read-only (get-session-ratings (session-id uint))
  (default-to { total-score: u0, count: u0 }
    (map-get? session-rating-totals { session-id: session-id }))
)

;; Get average rating scaled by 100 (e.g. 450 means 4.50 stars)
(define-read-only (get-average-rating (session-id uint))
  (let ((totals (get-session-ratings session-id)))
    (if (> (get count totals) u0)
      (/ (* (get total-score totals) u100) (get count totals))
      u0
    )
  )
)

;; Get a specific user's rating for a session
(define-read-only (get-user-rating (session-id uint) (rater principal))
  (map-get? session-ratings { session-id: session-id, rater: rater })
)

;; Get all plot ids owned by a principal
(define-read-only (get-owner-plots (owner principal))
  (default-to { plot-ids: (list) }
    (map-get? owner-plots { owner: owner }))
)

;; Get platform-wide statistics
(define-read-only (get-stats)
  {
    total-plots:     (var-get total-plots),
    total-sessions:  (var-get total-sessions),
    total-revenue:   (var-get total-revenue),
    next-plot-id:    (var-get next-plot-id),
    next-session-id: (var-get next-session-id),
    platform-wallet: (var-get platform-wallet)
  }
)

;; Get plot capacity utilization percentage (0-100)
(define-read-only (get-utilization (plot-id uint))
  (match (map-get? plots { plot-id: plot-id })
    plot
      (if (> (get capacity plot) u0)
        (/ (* (get enrolled plot) u100) (get capacity plot))
        u0
      )
    u0
  )
)

;; Check whether an active session is still within its planned duration
(define-read-only (is-session-within-duration (session-id uint))
  (match (map-get? sessions { session-id: session-id })
    session
      (if (is-eq (get state session) SESSION-STATE-ACTIVE)
        (<= stacks-block-height
            (+ (get started-at session) (get duration session)))
        false
      )
    false
  )
)

;; Get instructor record for a specific plot
(define-read-only (get-instructor-record (plot-id uint) (instructor principal))
  (map-get? plot-instructors { plot-id: plot-id, instructor: instructor })
)
