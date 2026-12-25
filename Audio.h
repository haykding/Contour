#pragma once
#ifdef __cplusplus
extern "C" {
#endif
typedef struct { double b0,b1,b2,a1,a2; int channel; } Filter;
Filter design(int type,double hz,double gain,double q,double rate,int channel);
double response(Filter filter,double hz,double rate);
typedef struct { double hz,gain,q; int kind; } EQBand;
int fitFlat(const double *hz,const double *db,int count,double rate,EQBand *result,int capacity,double low,double high);
int fitSmart(const double *hz,const double *db,int count,double rate,EQBand *result,int capacity,double low,double high);
int fitRegional(const double *hz,const double *db,int count,double rate,EQBand *out,int capacity,double low,double high,int smart,const double *tolerance,const int *noBoost);
void limitFit(EQBand *bands,int count,double rate,double boost,double cut);
typedef struct {double dryLUFS,wetLUFS,gainDB; int mode;} MatchReading;
MatchReading matchReading(void);
void setMatchedBypass(int enabled);
// Pass zero Hz to return smoothly to the original output.
void setFrequencyInspect(double hz,double q,double rate);
void configureEQ(const Filter *filters,int count,double preamp,double initialDryDB,int fixedIEC);
typedef struct { double feed, pole; int delay; } CrossfeedDSP;
CrossfeedDSP makeCrossfeed(double feed,double cutoff,double milliseconds,double rate);
// Maximum row sum for headroom, and power per uncorrelated input for matching.
typedef struct { double peakDB, powerDB; } MixResponse;
MixResponse mixResponse(CrossfeedDSP mix,double hz,double rate);
void configureStereoEQ(const Filter *filters,int count,double preamp,double initialDryDB,int fixedIEC,CrossfeedDSP mix);
unsigned beginBlind(const Filter *a,int na,double ga,CrossfeedDSP ma,
                    const Filter *b,int nb,double gb,CrossfeedDSP mb);
unsigned selectBlind(int b);
unsigned settledBlind(void);
int blindProtection(void);
void endBlind(void);
int protectionFrames(double rate,int enabled,int tp);
void iecReferenceWeights(const double *frequencies,int count,double rate,double *weights);
double outputRate(void);
const char *physicalFormat(unsigned id);
unsigned outputID(void);
void enumerateOutputs(void (^visit)(const char *uid,const char *name));
const char *outputName(void);
const char *outputUID(void);
int startEQ(int enableLimiter,double ceilingDB,int truePeak,unsigned expectedID,const char *expectedUID,double expectedRate);
double truePeakMaximum(void);
double truePeakGuardDB(void);
int truePeakDelayFrames(void);
double takeMinimumGain(void);
unsigned clippedFrames(void);
void stopEQ(void);
int health(void);
unsigned renderedBlocks(void);
double meter(void);
// Linear amplitudes, mean square over the last 300 ms and latched sample overload.
typedef struct { double peak,power,truePeak,maximum; int overload; } ChannelLevel;
typedef struct { ChannelLevel left,right; } StereoLevel;
typedef struct { StereoLevel pre,post; double gain; unsigned generation; } LevelReading;
void enableLevels(int enabled);
void resetLevels(void);
int readLevels(LevelReading *result);
void enableSpectrum(int enabled);
int readSpectrum(float *out,int count,double rate,double top);
// Optional display-only extension of the same spectrum read. XY is interleaved L/R.
typedef struct { double hz,db,correlation; } AnalyzerReading;
int readSpectrumFrame(float *out,int count,double rate,double top,
                      AnalyzerReading *reading,float *xy,int points);
int testEQ(void);
#ifdef CONTOUR_QA
void deviceTestRender(float *out,int protect,double ceiling);
double impulseMagnitude(const Filter *filters,int count,double hz,double rate);
void measureEQ(double rate,const double *hz,int count,double *db);
double comparisonTestGain(void);
Filter inspectTestFilter(void);
#endif
#ifdef __cplusplus
}
#endif
