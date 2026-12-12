# PCIe-Verification
Create two PCIe IPs which connect to each others for testing.
<img width="1625" height="1585" alt="image" src="https://github.com/user-attachments/assets/4582256f-61b7-40b8-9eeb-124b4dfb0bb3" />



Test plan:
PCIe_full_regression:                                                                                                                                                                                                                                                                                                             
|                                                                                                                                                                                                                                                                                                                                 
|-- 1. PCIe_enum_seq                                                                                                                                                                                                                                                                                                              
|      |-- Read vendor/device ID from EP
|      |-- Enable EP Memory Space Enable and Bus Master Enable                                                                                                                                                                                                                                                                    
|      |-- Read EP Command Register                                                                                                                                                                                                                                                                                               
|      |-- Set Base Address Register 0(BAR0)                                                                                                                                                                                                                                                                                      
|                                                                                                                                                                                                                                                                                                                                 
|-- 2. PCIe_directed_data_seq (8 PAIRS, TAG from 0x10 to 0x17)                                                                                                                                                                                                                                                                    
|      |-- MWr  : RP -> EP                                                                                                                                                                                                                                                                                                        
|      |-- cplD : EP -> RP                                                                                                                                                                                                                                                                                                        
|                                                                                                                                                                                                                                                                                                                                 
|-- 3. PCIe_Random_Data_seq (8 PAIRS, TAG from 0x20 to 0x27)                                                                                                                                                                                                                                                                      
|      |-- Randomize MWr                                                                                                                                                                                                                                                                                                          
|      |-- Randomize cplD                                                                                                                                                                                                                                                                                                          

1. PCIe_enum_seq
   <img width="1581" height="181" alt="image" src="https://github.com/user-attachments/assets/35799320-4ef5-4e3b-8055-a7def76db6bf" />

2. PCIe_directed_data_seq
   <img width="815" height="651" alt="image" src="https://github.com/user-attachments/assets/921ccbbc-859f-487d-8dec-64c076696ad1" />
   waveform:
   <img width="2093" height="268" alt="image" src="https://github.com/user-attachments/assets/7c45bdca-c876-4fb9-8896-1282056eb18c" />

   compare result :
   <img width="2286" height="693" alt="image" src="https://github.com/user-attachments/assets/815ac5c4-14b2-4739-ae7d-9a56689e0174" />

3. PCIe_Random_Data_seq
   <img width="2299" height="678" alt="image" src="https://github.com/user-attachments/assets/4cbdda07-ff6c-4bd4-95c4-d15003803536" />

Summary:
<img width="1189" height="341" alt="image" src="https://github.com/user-attachments/assets/a3b0b788-0027-4260-9446-e62d7843e830" />
