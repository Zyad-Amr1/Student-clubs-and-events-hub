Feature: Course registration
  As a student
  I want to register for courses
  So that I can build my timetable without breaking the rules

  Background:
    Given a student with ID "2023001"

  Scenario: Register within the limit
    When the student registers for "SET312" worth 3 hours
    Then the student has 3 registered hours

  Scenario: Block registration over 18 hours
    Given the student already has 15 registered hours
    When the student registers for "SET472" worth 4 hours
    Then the registration is refused with "credit-hour limit is 18"
    And the student has 15 registered hours

  Scenario: Block a duplicate course
    Given the student is registered for "SET312" worth 3 hours
    When the student registers for "SET312" worth 3 hours
    Then the registration is refused with "already registered"

  Scenario Outline: Check several course loads
    Given the student already has <current> registered hours
    When the student registers for "NEW101" worth <hours> hours
    Then the result is "<result>"

    Examples:
      | current | hours | result   |
      | 12      | 3     | accepted |
      | 15      | 3     | accepted |
      | 16      | 3     | refused  |

  Scenario: Drop a course and free its hours
    Given the student is registered for "SET312" worth 3 hours
    When the student drops "SET312"
    Then the student has 0 registered hours
    And the student is no longer registered for "SET312"
