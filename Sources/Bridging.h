// API privada de IOKit para hablar DDC/CI con monitores externos en Macs con Apple Silicon.
// (Es la misma vía que usan Lunar, MonitorControl y m1ddc.)
#import <CoreFoundation/CoreFoundation.h>
#import <IOKit/IOKitLib.h>

CF_ASSUME_NONNULL_BEGIN

typedef CFTypeRef IOAVService;

extern IOAVService _Nullable IOAVServiceCreateWithService(CFAllocatorRef _Nullable allocator, io_service_t service) CF_RETURNS_RETAINED;
extern IOReturn IOAVServiceReadI2C(IOAVService service, uint32_t chipAddress, uint32_t offset, void *outputBuffer, uint32_t outputBufferSize);
extern IOReturn IOAVServiceWriteI2C(IOAVService service, uint32_t chipAddress, uint32_t dataAddress, void *inputBuffer, uint32_t inputBufferSize);

CF_ASSUME_NONNULL_END
