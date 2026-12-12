# PCIe-Verification
Create two PCIe IPs which connect to each others for testing.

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
2. PCIe_directed_data_seq
   <img width="815" height="651" alt="image" src="https://github.com/user-attachments/assets/921ccbbc-859f-487d-8dec-64c076696ad1" />
   waveform:
   <img width="2093" height="268" alt="image" src="https://github.com/user-attachments/assets/7c45bdca-c876-4fb9-8896-1282056eb18c" />


4. PCIe_Random_Data_seq
