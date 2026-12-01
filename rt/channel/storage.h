/* Opaque synchronization storage shared with the native layout probes. */
typedef union { unsigned long long alignment; unsigned char bytes[80]; } BitChannelMutex;
typedef union { unsigned long long alignment; unsigned char bytes[64]; } BitChannelCondition;
