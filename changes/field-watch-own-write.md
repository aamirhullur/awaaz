### Fixed

- A fix made to a take could go unlearned when the field changed while Awaaz was reading it, such as a second take pasted into the same field or a key typed at that moment. Awaaz read the field's length and then its text, and a change between the two reads looked like an edit across the take, so it stopped watching the take without a result. It now reads the length again after the text and, when the two differ, reads the field again at the next look.
