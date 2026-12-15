### Fixed

- A meeting that ends with its call lines not sorted into speakers now says why in the system log, one line per meeting with no meeting content: no speaker models in the build, the speaker pass failed (with its error code), the 5 second sorting deadline passed, or the last meeting's speaker pass was still running when this one began. Before, the last case and a build without the models left no trace.
