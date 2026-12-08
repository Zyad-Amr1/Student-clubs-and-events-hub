Feature: Cross-workflow CampusConnect integration
  Students, Club Administrators, and Student Affairs execute connected
  onboarding, club approval, event reservation, waitlist promotion, membership,
  interview scheduling, and club lifecycle workflows end to end against PostgreSQL.

  Scenario: End-to-end onboarding, club approval, event waitlist promotion, and archival cascade
    Given a provisioned Student Affairs account and newly registered students
    When the creator requests a club and Student Affairs approves it
    And the new Club Admin creates and submits a one-seat event that Student Affairs approves
    And two students reserve the event and the confirmed student cancels
    Then the waitlisted student is promoted to confirmed in the reservations view
    When Student Affairs archives and later reactivates the club
    Then public discovery hides the archived club, cancels the active reservation, and keeps old events closed after reactivation

  Scenario: Club head revocation and replacement preserves membership applications and interview scheduling
    Given an approved club with a pending interview-required membership application
    When Student Affairs revokes the original Club Admin and approves a new Club Head applicant
    Then the former admin loses all club management endpoints while the new head schedules and publishes the interview

  Scenario: Deactivated waitlisted student is skipped during FIFO waitlist promotion
    Given a published one-seat event with one confirmed student and two waitlisted students
    When the first waitlisted student account is deactivated and the confirmed student cancels
    Then the second active waitlisted student is promoted directly to confirmed
