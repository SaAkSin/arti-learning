{ Puts the components on the palette of the IDE. Programs do not use this unit. }
unit LearningReg;

interface

procedure Register;

implementation

{$R LearningReg.dcr}

uses
  Classes, ArtiLearning.Learner, ArtiLearning.Runner;

procedure Register;
begin
  RegisterComponents('AI', [TQLearner, TOnnxRunner]);
end;

end.
