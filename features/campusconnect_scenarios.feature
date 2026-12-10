Feature: CampusConnect clubs, events, and membership
  Students and staff can use approved services and see only information their roles allow.

  Scenario: Show approved clubs
    Given a signed-in student and clubs with different approval and activity states
    When the student requests the club list
    Then only approved active clubs appear with public fields

  Scenario: Block unsigned club browsing
    Given a private club exists and the caller is not signed in
    When the caller requests the club list without signing in
    Then access is denied without showing club data

  Scenario: Block Student Affairs club browsing
    Given Student Affairs is signed in and a private club exists
    When Student Affairs requests the club list
    Then access is forbidden without showing club data

  Scenario: Hide unpublished events
    Given a signed-in student and a visible club with events in different states
    When the student opens the club details
    Then only approved published future events appear with public fields

  Scenario: Hide private clubs
    Given a signed-in student and clubs that should stay hidden
    When the student opens each hidden club and a missing club
    Then hidden and missing clubs return the same not-found response without private data

  Scenario: Approve a club, run a waitlist, and archive it
    Given Student Affairs and new student accounts exist
    When a student requests a club and Student Affairs approves it
    And the Club Admin submits a one-seat event and Student Affairs approves it
    And two students reserve the event and the confirmed student cancels
    Then the waiting student is confirmed in My Reservations
    When Student Affairs archives the club
    Then the club is hidden and its active reservation is cancelled
    And the student sees a lifecycle notice
    When Student Affairs reactivates the club
    Then its old event stays closed

  Scenario: Replace a Club Admin during interview booking
    Given an approved club and a pending interview-required membership application
    When Student Affairs replaces the Club Admin with an approved Club Head
    Then the former admin is blocked and the new admin sees the confirmed interview

  Scenario: Skip an inactive student in the waitlist
    Given a published one-seat event with one confirmed student and two waiting students
    When the first waiting student's account is deactivated and the confirmed student cancels
    Then the next active student is confirmed
