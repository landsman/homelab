Feature: Reading the blog

  The home page's menu leads to the posts. A hidden post is left out of the
  list: whoever has its address can read it.

  Scenario: From the home page to a post
    Given I am on the home page
    When I follow "Blog"
    Then I see the heading "Posts"
    When I follow "Ban fireworks the way we banned freons"
    Then I see the heading "Ban fireworks the way we banned freons"

  Scenario: A hidden post is read by its address, and missing from the list
    Given I open the post "hello"
    Then I see the heading "Hello"
    When I follow "Back"
    Then I see the heading "Posts"
    And I am not offered a link to "Hello"

  Scenario: A post updated today says so
    Given today is "2026-11-02"
    When I open the post "hello"
    Then I read that it was "updated today"

  Scenario: Around a Czech post, the page is Czech too
    Given I open the blog with "?qa=true"
    When I follow "Číst česky"
    And I follow "Nevybírejte peníze z bankomatu"
    Then I see the heading "Nevybírejte peníze z bankomatu"
    And I am offered a link to "Zpět"

  Scenario: The English list keeps to English, the Czech one marks the English posts
    Given I open the blog with "?qa=true"
    Then I am not offered a link to "Nevybírejte peníze z bankomatu"
    When I follow "Číst česky"
    Then the post "Only in English, a post kept for the tests" is marked "angličtina"

  Scenario: Checking hidden posts before they are out
    Given I open the blog with "?qa=true"
    When I follow "Hello"
    Then I see the heading "Hello"

  Scenario: A video in a post waits to be played
    Given I open the post "hello"
    Then I am offered a button to play the video

  Scenario: A video filmed upright has an upright frame
    Given I open the post "hello"
    Then the video "A little paws to relax, a Short" is taller than it is wide

  Scenario: Pointing at a video says what a click does
    Given I open the post "hello"
    When I point at the video
    Then I see the hint "Play video"

  Scenario: An Instagram post waits to be shown
    Given I open the post "hello"
    Then I am offered a button to show the Instagram post

  Scenario: What happened after a post was written stands apart from it
    Given I open the post "hello"
    Then I see a postscript from "October 20, 2026"

  Scenario: On a phone, a swipe steps through a gallery's pictures
    Given I open the post "hello"
    When I open the picture "A pug wrapped up"
    And I swipe left on it
    Then I see the picture captioned "Christian Joudrey"

  Scenario: Code in a post is coloured by its language
    Given I open the post "hello"
    Then the code's keywords stand out from the rest of it

  Scenario: A table can go without a header row
    Given I open the post "hello"
    Then I see a table with a header row
    And I see a table without one

  Scenario: A link in a post opens a new tab, so the post stays open
    Given I open the post "hello"
    Then the link "link out" opens in a new tab

  Scenario: Words in a post open the photo behind them
    Given I open the post "hello"
    When I follow "orange with smoke"
    Then I see the picture captioned "Anthony Quintano"

  Scenario: A letter in a post opens at a size to read
    Given I open the Czech post "ceska-komora-zivnostniku"
    When I open the letter "Přepis dopisu"
    Then I see the letter captioned "Přepis dopisu z 18. června 2024"

  Scenario: A post's picture has its place before it arrives
    Given the post's picture "ceska-komora-zivnostniku.jpg" never arrives
    When I open the Czech post "ceska-komora-zivnostniku"
    Then a blur of the picture holds its place

  Scenario: A shared link shows the post's own picture
    Given I open the post "ban-fireworks-for-good"
    Then a link to it is shared with the picture "Burnt-out fireworks"

  Scenario: A post reprinted elsewhere stays this site's in search
    Given I open the post "ban-fireworks-for-good"
    Then search engines are told its address here is the original

  Scenario: A post and its translation lead to each other
    Given I open the post "hello"
    When I follow "Číst česky"
    Then I see the heading "Ahoj"
    When I follow "Read in English"
    Then I see the heading "Hello"

  Scenario: A post and its translation are one entry in the list
    Given I open the blog with "?qa=true"
    Then I am offered a link to "Hello"
    And I am not offered a link to "Ahoj"

  Scenario: Back from a Czech post leads to the posts in Czech
    Given I open the blog with "?qa=true"
    When I follow "Číst česky"
    And I follow "Nevybírejte peníze z bankomatu"
    And I follow "Zpět"
    Then I see the heading "Články"

  Scenario: A Czech post keeps a one-letter word with the word after it
    Given I open the blog with ""
    When I follow "Číst česky"
    And I follow "Nevybírejte peníze z bankomatu"
    Then "z" and "bankomatu" in the title never part at the end of a line
    And "u" and "nás" in the text never part at the end of a line

  Scenario: A Czech post keeps a number with its unit
    Given I open the Czech post "policie-by-nas-mela-podvadet"
    Then "59" and "% zaměstnanců" in the text never part at the end of a line
    And "80" and "% z" in the text never part at the end of a line

  Scenario: An English post keeps a number with its unit
    Given I open the post "ban-fireworks-for-good"
    Then "9" and "million euros" in the text never part at the end of a line
