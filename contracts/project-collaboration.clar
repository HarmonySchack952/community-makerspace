;; Project Collaboration Contract
;; Facilitates collaborative projects among makerspace members with resource sharing, skill matching, and progress tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-already-member (err u205))
(define-constant err-project-full (err u206))
(define-constant err-invalid-project (err u207))

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var skill-counter uint u0)
(define-data-var milestone-counter uint u0)

;; Project proposals and details
(define-map projects
  { project-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 1000),
    creator: principal,
    status: (string-ascii 20),
    created-at: uint,
    started-at: (optional uint),
    completed-at: (optional uint),
    team-size: uint,
    max-team-size: uint,
    required-skills: (list 5 (string-ascii 50)),
    resources-needed: (string-ascii 500)
  }
)

;; Project team members
(define-map project-members
  { project-id: uint, member: principal }
  {
    role: (string-ascii 50),
    joined-at: uint,
    contribution-hours: uint,
    active: bool
  }
)

;; Member skills registry
(define-map member-skills
  { member: principal, skill: (string-ascii 50) }
  {
    proficiency-level: uint,
    verified: bool,
    verified-by: (optional principal),
    added-at: uint
  }
)

;; Project milestones
(define-map project-milestones
  { milestone-id: uint }
  {
    project-id: uint,
    title: (string-ascii 200),
    description: (string-ascii 500),
    target-date: uint,
    completed: bool,
    completed-at: (optional uint),
    created-by: principal
  }
)

;; Resource sharing requests
(define-map resource-requests
  { project-id: uint, resource-id: uint }
  {
    resource-description: (string-ascii 300),
    requested-by: principal,
    status: (string-ascii 20),
    requested-at: uint,
    fulfilled-at: (optional uint)
  }
)

;; Project innovations tracking
(define-map innovations
  { project-id: uint }
  {
    innovation-summary: (string-ascii 500),
    impact-description: (string-ascii 500),
    documented-by: principal,
    documented-at: uint,
    public: bool
  }
)

;; Member collaboration stats
(define-map collaboration-stats
  { member: principal }
  {
    projects-created: uint,
    projects-joined: uint,
    projects-completed: uint,
    total-contribution-hours: uint,
    skills-count: uint
  }
)

;; Public Functions

;; Submit project proposal
(define-public (submit-project-proposal 
    (title (string-ascii 200)) 
    (description (string-ascii 1000)) 
    (max-team-size uint)
    (required-skills (list 5 (string-ascii 50)))
    (resources-needed (string-ascii 500)))
  (let
    (
      (project-id (+ (var-get project-counter) u1))
      (current-stats (default-to 
        { projects-created: u0, projects-joined: u0, projects-completed: u0, total-contribution-hours: u0, skills-count: u0 }
        (map-get? collaboration-stats { member: tx-sender })
      ))
    )
    (map-set projects
      { project-id: project-id }
      {
        title: title,
        description: description,
        creator: tx-sender,
        status: "proposed",
        created-at: stacks-block-height,
        started-at: none,
        completed-at: none,
        team-size: u1,
        max-team-size: max-team-size,
        required-skills: required-skills,
        resources-needed: resources-needed
      }
    )
    
    ;; Add creator as first team member
    (map-set project-members
      { project-id: project-id, member: tx-sender }
      {
        role: "creator",
        joined-at: stacks-block-height,
        contribution-hours: u0,
        active: true
      }
    )
    
    ;; Update creator's stats
    (map-set collaboration-stats
      { member: tx-sender }
      (merge current-stats { projects-created: (+ (get projects-created current-stats) u1) })
    )
    
    (var-set project-counter project-id)
    (ok project-id)
  )
)

;; Join project team
(define-public (join-project (project-id uint) (role (string-ascii 50)))
  (let
    (
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (current-stats (default-to 
        { projects-created: u0, projects-joined: u0, projects-completed: u0, total-contribution-hours: u0, skills-count: u0 }
        (map-get? collaboration-stats { member: tx-sender })
      ))
    )
    (asserts! (is-none (map-get? project-members { project-id: project-id, member: tx-sender })) err-already-member)
    (asserts! (< (get team-size project-data) (get max-team-size project-data)) err-project-full)
    (asserts! (or (is-eq (get status project-data) "proposed") (is-eq (get status project-data) "active")) err-invalid-status)
    
    (map-set project-members
      { project-id: project-id, member: tx-sender }
      {
        role: role,
        joined-at: stacks-block-height,
        contribution-hours: u0,
        active: true
      }
    )
    
    ;; Update project team size
    (map-set projects
      { project-id: project-id }
      (merge project-data { team-size: (+ (get team-size project-data) u1) })
    )
    
    ;; Update member stats
    (map-set collaboration-stats
      { member: tx-sender }
      (merge current-stats { projects-joined: (+ (get projects-joined current-stats) u1) })
    )
    
    (ok true)
  )
)

;; Start project
(define-public (start-project (project-id uint))
  (let
    (
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator project-data)) err-unauthorized)
    (asserts! (is-eq (get status project-data) "proposed") err-invalid-status)
    
    (map-set projects
      { project-id: project-id }
      (merge project-data { status: "active", started-at: (some stacks-block-height) })
    )
    
    (ok true)
  )
)

;; Add skill to member profile
(define-public (add-skill (skill (string-ascii 50)) (proficiency-level uint))
  (let
    (
      (current-stats (default-to 
        { projects-created: u0, projects-joined: u0, projects-completed: u0, total-contribution-hours: u0, skills-count: u0 }
        (map-get? collaboration-stats { member: tx-sender })
      ))
    )
    (asserts! (is-none (map-get? member-skills { member: tx-sender, skill: skill })) err-already-exists)
    
    (map-set member-skills
      { member: tx-sender, skill: skill }
      {
        proficiency-level: proficiency-level,
        verified: false,
        verified-by: none,
        added-at: stacks-block-height
      }
    )
    
    ;; Update skills count
    (map-set collaboration-stats
      { member: tx-sender }
      (merge current-stats { skills-count: (+ (get skills-count current-stats) u1) })
    )
    
    (ok true)
  )
)

;; Verify member skill
(define-public (verify-skill (member principal) (skill (string-ascii 50)))
  (let
    (
      (skill-data (unwrap! (map-get? member-skills { member: member, skill: skill }) err-not-found))
    )
    (map-set member-skills
      { member: member, skill: skill }
      (merge skill-data { verified: true, verified-by: (some tx-sender) })
    )
    
    (ok true)
  )
)

;; Log contribution hours
(define-public (log-contribution (project-id uint) (hours uint))
  (let
    (
      (member-data (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-found))
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (current-stats (default-to 
        { projects-created: u0, projects-joined: u0, projects-completed: u0, total-contribution-hours: u0, skills-count: u0 }
        (map-get? collaboration-stats { member: tx-sender })
      ))
    )
    (asserts! (get active member-data) err-unauthorized)
    (asserts! (is-eq (get status project-data) "active") err-invalid-status)
    
    ;; Update project member hours
    (map-set project-members
      { project-id: project-id, member: tx-sender }
      (merge member-data { contribution-hours: (+ (get contribution-hours member-data) hours) })
    )
    
    ;; Update member total hours
    (map-set collaboration-stats
      { member: tx-sender }
      (merge current-stats { total-contribution-hours: (+ (get total-contribution-hours current-stats) hours) })
    )
    
    (ok true)
  )
)

;; Create project milestone
(define-public (create-milestone (project-id uint) (title (string-ascii 200)) (description (string-ascii 500)) (target-date uint))
  (let
    (
      (milestone-id (+ (var-get milestone-counter) u1))
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (member-data (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-found))
    )
    (asserts! (get active member-data) err-unauthorized)
    
    (map-set project-milestones
      { milestone-id: milestone-id }
      {
        project-id: project-id,
        title: title,
        description: description,
        target-date: target-date,
        completed: false,
        completed-at: none,
        created-by: tx-sender
      }
    )
    
    (var-set milestone-counter milestone-id)
    (ok milestone-id)
  )
)

;; Complete milestone
(define-public (complete-milestone (milestone-id uint))
  (let
    (
      (milestone-data (unwrap! (map-get? project-milestones { milestone-id: milestone-id }) err-not-found))
      (member-data (unwrap! (map-get? project-members { project-id: (get project-id milestone-data), member: tx-sender }) err-not-found))
    )
    (asserts! (get active member-data) err-unauthorized)
    (asserts! (not (get completed milestone-data)) err-invalid-status)
    
    (map-set project-milestones
      { milestone-id: milestone-id }
      (merge milestone-data { completed: true, completed-at: (some stacks-block-height) })
    )
    
    (ok true)
  )
)

;; Request resources
(define-public (request-resource (project-id uint) (resource-id uint) (resource-description (string-ascii 300)))
  (let
    (
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (member-data (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-found))
    )
    (asserts! (get active member-data) err-unauthorized)
    (asserts! (is-eq (get status project-data) "active") err-invalid-status)
    
    (map-set resource-requests
      { project-id: project-id, resource-id: resource-id }
      {
        resource-description: resource-description,
        requested-by: tx-sender,
        status: "pending",
        requested-at: stacks-block-height,
        fulfilled-at: none
      }
    )
    
    (ok true)
  )
)

;; Fulfill resource request
(define-public (fulfill-resource-request (project-id uint) (resource-id uint))
  (let
    (
      (request-data (unwrap! (map-get? resource-requests { project-id: project-id, resource-id: resource-id }) err-not-found))
    )
    (map-set resource-requests
      { project-id: project-id, resource-id: resource-id }
      (merge request-data { status: "fulfilled", fulfilled-at: (some stacks-block-height) })
    )
    
    (ok true)
  )
)

;; Document innovation
(define-public (document-innovation (project-id uint) (innovation-summary (string-ascii 500)) (impact-description (string-ascii 500)) (public bool))
  (let
    (
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (member-data (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-found))
    )
    (asserts! (get active member-data) err-unauthorized)
    
    (map-set innovations
      { project-id: project-id }
      {
        innovation-summary: innovation-summary,
        impact-description: impact-description,
        documented-by: tx-sender,
        documented-at: stacks-block-height,
        public: public
      }
    )
    
    (ok true)
  )
)

;; Complete project
(define-public (complete-project (project-id uint))
  (let
    (
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator project-data)) err-unauthorized)
    (asserts! (is-eq (get status project-data) "active") err-invalid-status)
    
    (map-set projects
      { project-id: project-id }
      (merge project-data { status: "completed", completed-at: (some stacks-block-height) })
    )
    
    ;; Update completion stats for all team members
    (ok true)
  )
)

;; Leave project
(define-public (leave-project (project-id uint))
  (let
    (
      (member-data (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-found))
      (project-data (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (not (is-eq tx-sender (get creator project-data))) err-unauthorized)
    
    (map-set project-members
      { project-id: project-id, member: tx-sender }
      (merge member-data { active: false })
    )
    
    ;; Update project team size
    (map-set projects
      { project-id: project-id }
      (merge project-data { team-size: (- (get team-size project-data) u1) })
    )
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-project-member (project-id uint) (member principal))
  (map-get? project-members { project-id: project-id, member: member })
)

(define-read-only (get-member-skill (member principal) (skill (string-ascii 50)))
  (map-get? member-skills { member: member, skill: skill })
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? project-milestones { milestone-id: milestone-id })
)

(define-read-only (get-resource-request (project-id uint) (resource-id uint))
  (map-get? resource-requests { project-id: project-id, resource-id: resource-id })
)

(define-read-only (get-innovation (project-id uint))
  (map-get? innovations { project-id: project-id })
)

(define-read-only (get-collaboration-stats (member principal))
  (map-get? collaboration-stats { member: member })
)

(define-read-only (get-project-counter)
  (ok (var-get project-counter))
)

(define-read-only (get-milestone-counter)
  (ok (var-get milestone-counter))
)

;; title: project-collaboration
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

