{ Puts the component on the palette of the IDE. Programs do not use this unit. }
unit LearningReg;

interface

procedure Register;

implementation

{$R LearningReg.dcr}

uses
  Classes, ArtiLearning.Learner;

procedure Register;
begin
  RegisterComponents('AI', [TQLearner]);
end;

end.
