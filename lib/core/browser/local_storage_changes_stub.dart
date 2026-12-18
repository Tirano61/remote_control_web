/// Outside a browser there are no other tabs: nothing ever changes.
Stream<void> localStorageChanges(Set<String> keys) => const Stream.empty();
