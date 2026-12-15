### Fixed

- A slow save, a long Export All or Quit closing the history can no longer stall everything else Awaaz does, transcription included. Work that waited for the history to be free held one of the few threads Awaaz shares among all its tasks, one per core, and once enough waited at the same time nothing else could run until the history was free again. That work now waits on threads of its own.
