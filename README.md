# CampusPlots

A Clarity smart contract deployed on the Stacks blockchain that powers virtual classrooms and lecture halls for online learning institutions. CampusPlots enables institutions and educators to create, manage, and monetize campus plots (classrooms, lecture halls, labs, and seminar rooms), with built-in enrollment, live session management, attendance tracking, and a decentralized rating system.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Contract Architecture](#contract-architecture)
  - [Constants](#constants)
  - [Data Maps](#data-maps)
  - [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Plot Management](#plot-management)
  - [Instructor Management](#instructor-management)
  - [Enrollment](#enrollment)
  - [Session Management](#session-management)
  - [Ratings](#ratings)
  - [Platform Administration](#platform-administration)
  - [Read-Only Functions](#read-only-functions)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)

---

## Overview

CampusPlots treats each virtual room as a first-class on-chain resource called a **plot**. Plots are owned by principals who configure them, assign instructors, set enrollment fees, and manage sessions. Students enroll in plots (paying optional fees), join live sessions, and rate completed sessions. A configurable platform fee (2.5%) is collected on every paid enrollment to sustain the platform.

---

## Features

**Plot Management**
- Create plots of four types: classroom, lecture hall, lab, and seminar room
- Set capacity limits (up to 500 participants)
- Configure free or paid enrollment with four pricing tiers (Free, Basic at 1 STX, Standard at 5 STX, Premium at 10 STX)
- Update metadata, deactivate plots, or transfer ownership to another principal

**Instructor Management**
- Plot owners are automatically registered as instructors on their own plots
- Owners can assign and revoke instructor permissions for additional principals
- The plot owner cannot be removed as an instructor through the revocation path

**Enrollment**
- Students, instructors, and auditors can enroll in active plots
- Enrollment fees are split automatically: 97.5% to the plot owner, 2.5% to the platform wallet
- Plot owners can remove students; students can unenroll themselves
- Enrollment counter is maintained live on the plot record

**Session Lifecycle**
- Instructors and plot owners can schedule, start, and end sessions
- Sessions move through three states: scheduled, active, and ended
- Enrolled participants can join and leave active sessions
- Per-session attendance records track join/leave block heights
- Session attendance is also reflected on each student's enrollment record

**Rating System**
- Enrolled students can rate ended sessions on a 1 to 5 star scale
- Each student may submit one rating per session
- Aggregate totals and an integer average (scaled by 100 for two-decimal precision) are queryable on-chain

**Platform Statistics**
- Global counters for total plots, total sessions, and total revenue collected
- Per-plot capacity utilization percentage
- Duration tracking to determine whether a live session is still within its planned block window

---

## Contract Architecture

### Constants

| Name | Value | Description |
|------|-------|-------------|
| `PLOT-TYPE-CLASSROOM` | `u1` | Standard classroom |
| `PLOT-TYPE-LECTURE-HALL` | `u2` | Large lecture hall |
| `PLOT-TYPE-LAB` | `u3` | Laboratory |
| `PLOT-TYPE-SEMINAR` | `u4` | Seminar room |
| `SESSION-STATE-SCHEDULED` | `u0` | Session created but not started |
| `SESSION-STATE-ACTIVE` | `u1` | Session currently in progress |
| `SESSION-STATE-ENDED` | `u2` | Session has been closed |
| `ROLE-STUDENT` | `u1` | Standard student enrollee |
| `ROLE-INSTRUCTOR` | `u2` | Instructor enrollee |
| `ROLE-AUDITOR` | `u3` | Auditor enrollee |
| `TIER-FREE` | `u0` | No enrollment fee |
| `TIER-BASIC` | `u1000000` | 1 STX enrollment fee |
| `TIER-STANDARD` | `u5000000` | 5 STX enrollment fee |
| `TIER-PREMIUM` | `u10000000` | 10 STX enrollment fee |
| `MAX-CAPACITY` | `u500` | Maximum enrollees per plot |
| `PLATFORM-FEE-BPS` | `u250` | 2.5% platform fee in basis points |

### Data Maps

| Map | Key | Description |
|-----|-----|-------------|
| `plots` | `plot-id` | Core plot record (owner, type, capacity, price, session count, earnings) |
| `owner-plots` | `owner` | List of up to 50 plot IDs associated with a given owner |
| `enrollments` | `plot-id, student` | Per-student enrollment record (role, attendance count, fee paid) |
| `sessions` | `session-id` | Session record (plot, instructor, state, timing, attendee count) |
| `attendance` | `session-id, attendee` | Per-attendee join/leave timestamps and presence flag |
| `plot-instructors` | `plot-id, instructor` | Approved instructor record for a plot |
| `session-ratings` | `session-id, rater` | Individual star rating submitted by a student |
| `session-rating-totals` | `session-id` | Aggregate total score and rating count for a session |

### Error Codes

| Constant | Code | Meaning |
|----------|------|---------|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller does not have permission for the operation |
| `ERR-PLOT-NOT-FOUND` | `u101` | No plot exists with the given ID |
| `ERR-PLOT-ALREADY-EXISTS` | `u102` | Plot already registered (reserved) |
| `ERR-ALREADY-ENROLLED` | `u103` | Caller is already enrolled in the plot |
| `ERR-NOT-ENROLLED` | `u104` | Caller is not enrolled in the plot |
| `ERR-PLOT-FULL` | `u105` | Plot or session has reached capacity |
| `ERR-SESSION-NOT-FOUND` | `u106` | No session exists with the given ID |
| `ERR-SESSION-ACTIVE` | `u107` | Session is already active |
| `ERR-SESSION-NOT-ACTIVE` | `u108` | Session is not currently active |
| `ERR-INVALID-PARAM` | `u109` | A supplied parameter is out of range or malformed |
| `ERR-INSUFFICIENT-FUNDS` | `u110` | Caller does not have enough STX |
| `ERR-PLOT-INACTIVE` | `u111` | Plot is deactivated and cannot accept new activity |
| `ERR-NOT-INSTRUCTOR` | `u112` | Target principal is not an instructor on the plot |
| `ERR-ALREADY-INSTRUCTOR` | `u113` | Target principal is already an instructor on the plot |
| `ERR-SESSION-ENDED` | `u114` | Session has already ended |
| `ERR-TRANSFER-FAILED` | `u115` | STX transfer did not succeed |

---

## Contract Functions

### Plot Management

---

#### `create-plot`

```
(create-plot (name (string-ascii 64)) (description (string-ascii 256)) (plot-type uint) (capacity uint) (price uint))
```

Creates a new campus plot and registers the caller as both owner and approved instructor.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 64` | Display name for the plot (must not be empty) |
| `description` | `string-ascii 256` | Description of the plot |
| `plot-type` | `uint` | One of the four `PLOT-TYPE-*` constants |
| `capacity` | `uint` | Maximum number of enrollees (1 to 500) |
| `price` | `uint` | Enrollment fee in micro-STX (0 for free) |

Returns `(ok uint)` with the newly assigned plot ID, or an error if parameters are invalid.

---

#### `update-plot`

```
(update-plot (plot-id uint) (name (string-ascii 64)) (description (string-ascii 256)) (capacity uint) (price uint) (is-active bool))
```

Updates the mutable fields of an existing plot. Caller must be the plot owner. Capacity cannot be set below the current enrolled count.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the plot to update |
| `name` | `string-ascii 64` | New display name |
| `description` | `string-ascii 256` | New description |
| `capacity` | `uint` | New capacity (must be >= current enrolled count) |
| `price` | `uint` | New enrollment fee in micro-STX |
| `is-active` | `bool` | Whether the plot should accept enrollments and sessions |

Returns `(ok true)` on success.

---

#### `deactivate-plot`

```
(deactivate-plot (plot-id uint))
```

Sets the plot's `is-active` flag to `false`. Caller must be the plot owner. A deactivated plot cannot accept new enrollments or sessions.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the plot to deactivate |

Returns `(ok true)` on success.

---

#### `transfer-plot`

```
(transfer-plot (plot-id uint) (new-owner principal))
```

Transfers ownership of a plot to a new principal and automatically grants the new owner instructor permissions. Caller must be the current owner and cannot transfer to themselves.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the plot to transfer |
| `new-owner` | `principal` | Address of the new owner |

Returns `(ok true)` on success.

---

### Instructor Management

---

#### `add-instructor`

```
(add-instructor (plot-id uint) (instructor principal))
```

Approves a principal as an instructor on the specified plot. Only the plot owner may call this function. Returns `ERR-ALREADY-INSTRUCTOR` if the principal is already an approved instructor.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the target plot |
| `instructor` | `principal` | Address to grant instructor access |

Returns `(ok true)` on success.

---

#### `remove-instructor`

```
(remove-instructor (plot-id uint) (instructor principal))
```

Revokes instructor permissions for a principal. Only the plot owner may call this function. The plot owner's own instructor record cannot be revoked.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the target plot |
| `instructor` | `principal` | Address to revoke instructor access from |

Returns `(ok true)` on success.

---

### Enrollment

---

#### `enroll`

```
(enroll (plot-id uint) (role uint))
```

Enrolls the caller in an active plot under a specified role. If the plot has a non-zero enrollment fee, the fee is split and transferred automatically: 97.5% to the plot owner and 2.5% to the platform wallet. The caller must have sufficient STX balance.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the plot to enroll in |
| `role` | `uint` | One of `ROLE-STUDENT` (`u1`), `ROLE-INSTRUCTOR` (`u2`), or `ROLE-AUDITOR` (`u3`) |

Returns `(ok true)` on success.

---

#### `unenroll`

```
(unenroll (plot-id uint))
```

Removes the caller's active enrollment from a plot. Enrolled count on the plot is decremented. No refund is issued.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the plot to unenroll from |

Returns `(ok true)` on success.

---

#### `remove-student`

```
(remove-student (plot-id uint) (student principal))
```

Allows the plot owner to forcibly remove a student's enrollment. Decrements the enrolled count.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the target plot |
| `student` | `principal` | Address of the student to remove |

Returns `(ok true)` on success.

---

### Session Management

---

#### `schedule-session`

```
(schedule-session (plot-id uint) (title (string-ascii 64)) (description (string-ascii 256)) (duration uint) (max-attendees uint))
```

Schedules a new session in a plot. The caller must be the plot owner or an approved instructor. The effective attendee cap is the lesser of `max-attendees` and the plot's total capacity.

| Parameter | Type | Description |
|-----------|------|-------------|
| `plot-id` | `uint` | ID of the plot hosting the session |
| `title` | `string-ascii 64` | Session title (must not be empty) |
| `description` | `string-ascii 256` | Session description |
| `duration` | `uint` | Planned duration in Stacks blocks |
| `max-attendees` | `uint` | Maximum number of simultaneous attendees |

Returns `(ok uint)` with the newly assigned session ID.

---

#### `start-session`

```
(start-session (session-id uint))
```

Transitions a scheduled session to the active state. Records the `started-at` block height. Only the session's assigned instructor or the plot owner may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `session-id` | `uint` | ID of the session to start |

Returns `(ok true)` on success.

---

#### `end-session`

```
(end-session (session-id uint))
```

Closes an active session and records the `ended-at` block height. Only the assigned instructor or plot owner may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `session-id` | `uint` | ID of the session to end |

Returns `(ok true)` on success.

---

#### `join-session`

```
(join-session (session-id uint))
```

Allows an enrolled student to join a currently active session. The session must not be at capacity and the caller must not already be marked as present. Increments the session's live attendee count and the student's `sessions-attended` counter.

| Parameter | Type | Description |
|-----------|------|-------------|
| `session-id` | `uint` | ID of the active session to join |

Returns `(ok true)` on success.

---

#### `leave-session`

```
(leave-session (session-id uint))
```

Marks the caller as no longer present in a session, recording the `left-at` block height. Decrements the session's live attendee count.

| Parameter | Type | Description |
|-----------|------|-------------|
| `session-id` | `uint` | ID of the session to leave |

Returns `(ok true)` on success.

---

### Ratings

---

#### `rate-session`

```
(rate-session (session-id uint) (rating uint))
```

Submits a star rating (1 to 5) for a session that has ended. Only enrolled students may rate, and each student is limited to one rating per session. Updates the aggregate total score and count stored in `session-rating-totals`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `session-id` | `uint` | ID of the ended session to rate |
| `rating` | `uint` | Integer rating from `u1` to `u5` inclusive |

Returns `(ok true)` on success.

---

### Platform Administration

---

#### `set-platform-wallet`

```
(set-platform-wallet (new-wallet principal))
```

Updates the address that receives the 2.5% platform fee on every paid enrollment. Only the contract owner (the principal that deployed the contract) may call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `new-wallet` | `principal` | New platform fee recipient address |

Returns `(ok true)` on success.

---

### Read-Only Functions

---

#### `get-plot`

```
(get-plot (plot-id uint))
```

Returns the full plot record for the given ID, or `none` if not found.

---

#### `get-session`

```
(get-session (session-id uint))
```

Returns the full session record for the given ID, or `none` if not found.

---

#### `get-enrollment`

```
(get-enrollment (plot-id uint) (student principal))
```

Returns the enrollment record for a specific student in a specific plot, or `none` if not found.

---

#### `check-enrollment`

```
(check-enrollment (plot-id uint) (user principal))
```

Returns `true` if the given principal has an active enrollment in the plot, `false` otherwise.

---

#### `check-instructor`

```
(check-instructor (plot-id uint) (user principal))
```

Returns `true` if the given principal is an approved instructor on the plot, `false` otherwise.

---

#### `get-attendance`

```
(get-attendance (session-id uint) (attendee principal))
```

Returns the attendance record for a specific attendee in a specific session, including join/leave block heights and current presence status.

---

#### `get-session-ratings`

```
(get-session-ratings (session-id uint))
```

Returns the aggregate rating record for a session as `{ total-score: uint, count: uint }`. Defaults to zero values if no ratings have been submitted.

---

#### `get-average-rating`

```
(get-average-rating (session-id uint))
```

Returns the average rating for a session as an integer scaled by 100. For example, a return value of `u450` represents an average of 4.50 stars. Returns `u0` if no ratings exist.

---

#### `get-user-rating`

```
(get-user-rating (session-id uint) (rater principal))
```

Returns the individual rating record submitted by a specific principal for a session, or `none` if no rating has been submitted.

---

#### `get-owner-plots`

```
(get-owner-plots (owner principal))
```

Returns the list of plot IDs (up to 50) owned by the given principal as `{ plot-ids: (list 50 uint) }`.

---

#### `get-stats`

```
(get-stats)
```

Returns a platform-wide statistics tuple:

```
{
  total-plots:     uint,
  total-sessions:  uint,
  total-revenue:   uint,
  next-plot-id:    uint,
  next-session-id: uint,
  platform-wallet: principal
}
```

---

#### `get-utilization`

```
(get-utilization (plot-id uint))
```

Returns the current enrollment as a percentage of the plot's total capacity (0 to 100). Returns `u0` if the plot does not exist or has zero capacity.

---

#### `is-session-within-duration`

```
(is-session-within-duration (session-id uint))
```

Returns `true` if the session is currently active and the current block height is within the planned duration window (`started-at + duration`). Returns `false` for non-active or expired sessions.

---

#### `get-instructor-record`

```
(get-instructor-record (plot-id uint) (instructor principal))
```

Returns the raw instructor permission record `{ approved: bool, added-at: uint }` for a given plot and principal, or `none` if no record exists.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for testing scripts)
- A [Hiro Wallet](https://wallet.hiro.so/) or compatible Stacks wallet for mainnet/testnet deployment

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / Windows (via installer script)**

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Initialize the Project

```bash
git clone https://github.com/your-org/campus-plots.git
cd campus-plots
```

If starting fresh, initialize a Clarinet project and add the contract:

```bash
clarinet new campus-plots
cd campus-plots
clarinet contract new campus-plots
```

Place the contract source in `contracts/campus-plots.clar`.

### Run Tests

```bash
clarinet test
```

### Check Contract Syntax

```bash
clarinet check
```

### Open the REPL

```bash
clarinet console
```

---

## Deployment

### Testnet Deployment

1. Configure your deployer wallet in `settings/Devnet.toml` or `settings/Testnet.toml` with a funded Stacks testnet address. Testnet STX can be obtained from the [Stacks Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy using the Clarinet CLI:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Verify the deployment on the [Stacks Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

> Mainnet deployment requires real STX to cover transaction fees. Ensure the contract has been thoroughly tested on testnet before proceeding.

1. Update `settings/Mainnet.toml` with your funded mainnet deployer address.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. Record the deployed contract address and verify it on the [Stacks Explorer (Mainnet)](https://explorer.hiro.so/).

### Post-Deployment Configuration

After deployment, call `set-platform-wallet` to configure the address that will receive platform fees if it differs from the deployer address:

```clarity
(contract-call? .campus-plots set-platform-wallet 'SP_YOUR_PLATFORM_WALLET_ADDRESS)
```

---

## Usage Examples

The following examples use Clarinet console syntax. Replace placeholder addresses and IDs as appropriate.

**Create a lecture hall with a 5 STX enrollment fee**

```clarity
(contract-call? .campus-plots create-plot
  "Introduction to Blockchain"
  "A foundational course covering distributed ledger technology."
  u2
  u200
  u5000000)
```

**Add an instructor to a plot**

```clarity
(contract-call? .campus-plots add-instructor u1 'SP_INSTRUCTOR_ADDRESS)
```

**Enroll as a student**

```clarity
(contract-call? .campus-plots enroll u1 u1)
```

**Schedule a session lasting 144 blocks (approximately 24 hours)**

```clarity
(contract-call? .campus-plots schedule-session
  u1
  "Week 1: What is a Blockchain?"
  "Covers the fundamentals of distributed ledgers and consensus."
  u144
  u50)
```

**Start and end a session**

```clarity
(contract-call? .campus-plots start-session u1)
(contract-call? .campus-plots end-session u1)
```

**Rate a completed session**

```clarity
(contract-call? .campus-plots rate-session u1 u5)
```

**Query platform statistics**

```clarity
(contract-call? .campus-plots get-stats)
```

**Check capacity utilization for a plot**

```clarity
(contract-call? .campus-plots get-utilization u1)
```