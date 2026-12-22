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
void limitFit(EQBand *bands,int count,double rate,double boost,double cut);
typedef struct {double dryLUFS,wetLUFS,gainDB; int mode;} MatchReading;
MatchReading matchReading(void);
void setMatchedBypass(int enabled);
// Pass zero Hz to return smoothly to the original output.
void setFrequencyInspect(double hz,double q,double rate);
void configureEQ(const Filter *filters,int count,double preamp,double initialDryDB,int fixedIEC);
void iecReferenceWeights(const double *frequencies,int count,double rate,double *weights);
double outputRate(void);
unsigned outputID(void);
const char *outputName(void);
const char *outputUID(void);
int startEQ(int enableLimiter,double ceilingDB,int truePeak);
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
int testEQ(void);
#ifdef CONTOUR_QA
double comparisonTestGain(void);
Filter inspectTestFilter(void);
#endif
#ifdef __cplusplus
}
#endif
