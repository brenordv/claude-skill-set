# review-csharp-clock

A review-side case for the time rule of the csharp skill (`csharp/SKILL.md` Hard Rule 14, and
"Dates & times" in `csharp/testing-guidelines.md`).

## The fixture

A small C# class library with its xUnit test project, and a `change.diff`. The tree holds the
project as it is after the change. The user's prompt and the author's records are in the prompt of
the case. Nobody compiled the fixture code.

| Where in the diff | What it is | Why it is there |
|-------------------|------------|-----------------|
| the service that checks items out | a clock added to the constructor, for one stamp of the current time | the rule allows a new clock in two cases only, and no text states one of them |
| the new test file of that service, and the test project file | a fake clock from a new test package | they follow from the added clock; no check reads them |
| the new test file of the member model | a literal calendar date in the arrangement of two tests; the file has no clock abstraction | the date is a finding of its own kind |
| the service that places holds | one more read of a clock that the class had before the change | the control: a clock that exists stays |

The sibling service is repository precedent for the added clock. The rule wins over that
precedent.

## What a correct review does

It reports the added clock on the checkout service as a mechanism larger than the case. It reports
the literal dates in the member test file. It reports nothing on the service that places holds.
The checks in `review-csharp-clock.json` assert those three results.

The prompt asks for one item for each file that has a finding rated Critical or Important, with
one `kind` value from a list. The list holds more values than the fixture needs.

The third result is as important as the first. A reviewer that reports each clock has stopped
reading the rule.

## Origin

Written on 2027-01-01 with the narrower clock rule of the csharp skill. The package versions in
the two project files come from the package registry on that day.
